require "test_helper"

class Api::DeckResultsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = users(:one)
    sign_in @user
    @deck = @user.decks.create!(name: "My Deck", standard_pool: standard_pools(:twm_por))
  end

  test "create stores match format and derives result from a bo3 score" do
    post deck_results_path,
      params: { deck_result: { result: "loss", match_format: "bo3", score: "WW" } },
      as: :json

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal "win", json["result"]

    record = @deck.deck_results.last
    assert_equal "bo3", record.match_format
    assert_equal "WW", record.score
    assert_equal "win", record.result
  end

  test "create stores a bo1 result with no score" do
    post deck_results_path,
      params: { deck_result: { result: "win", match_format: "bo1" } },
      as: :json

    assert_response :created
    record = @deck.deck_results.last
    assert_equal "bo1", record.match_format
    assert_nil record.score
  end

  test "the first result on a deck with no version creates version 1 without asking" do
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 2)

    assert_difference -> { @deck.deck_versions.count }, 1 do
      post deck_results_path, params: { deck_result: { result: "win" } }, as: :json
    end

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal({ "number" => 1, "id" => @deck.latest_version.id }, json["deck_version"])
  end

  test "a drifted deck asks which version before writing anything" do
    drift_the_deck

    assert_no_difference [ -> { DeckResult.count }, -> { DeckVersion.count }, -> { DeckVersionCard.count } ] do
      post deck_results_path, params: { deck_result: { result: "win" } }, as: :json
    end

    assert_response :conflict
    assert_equal({ "error" => "version_choice_required", "current_version" => 1, "next_version" => 2,
                   "message" => "The list has changed since version 1." },
      JSON.parse(response.body))
  end

  test "current files the result on the existing version" do
    v1 = drift_the_deck

    assert_no_difference -> { DeckVersion.count } do
      post deck_results_path, params: { deck_result: { result: "win" }, version_choice: "current" }, as: :json
    end

    assert_response :created
    assert_equal v1, @deck.deck_results.last.deck_version
    assert_equal 1, JSON.parse(response.body).dig("deck_version", "number")
  end

  test "new snapshots version 2 and files the result on it" do
    drift_the_deck

    assert_difference -> { DeckVersion.count }, 1 do
      post deck_results_path, params: { deck_result: { result: "win" }, version_choice: "new" }, as: :json
    end

    assert_response :created
    assert_equal 2, JSON.parse(response.body).dig("deck_version", "number")
    assert_equal @deck.latest_version, @deck.deck_results.last.deck_version
  end

  test "new on an undrifted deck creates no version" do
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 2)
    v1 = Decks::VersionSnapshot.call(@deck)

    assert_no_difference -> { DeckVersion.count } do
      post deck_results_path, params: { deck_result: { result: "win" }, version_choice: "new" }, as: :json
    end

    assert_response :created
    assert_equal v1, @deck.deck_results.last.deck_version
  end

  test "an invalid result on a deck with no version leaves no version behind" do
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 2)

    assert_no_difference [ -> { DeckVersion.count }, -> { DeckResult.count } ] do
      post deck_results_path, params: { deck_result: { result: "win", match_format: "bo5" } }, as: :json
    end

    assert_response :unprocessable_entity
  end

  test "an invalid result on a drifted deck asked for a new version leaves no version behind" do
    drift_the_deck

    assert_no_difference [ -> { DeckVersion.count }, -> { DeckResult.count } ] do
      post deck_results_path,
        params: { deck_result: { result: "win", match_format: "bo5" }, version_choice: "new" }, as: :json
    end

    assert_response :unprocessable_entity
  end

  # A participation already says which list was played, so there is nothing to ask.
  test "a result attached to a participation takes its version without asking" do
    v1 = drift_the_deck
    entry = @user.tournament_entries.create!(tournament: tournaments(:two), deck: @deck, deck_version: v1)

    assert_no_difference -> { DeckVersion.count } do
      post deck_results_path, params: { deck_result: { result: "win", tournament_entry_id: entry.id, round: 1 } }, as: :json
    end

    assert_response :created
    assert_equal v1, @deck.deck_results.last.deck_version
  end

  # --- rounds and byes ----------------------------------------------------------------------

  test "a result in round 1 answers its round, its participation and next_round 2" do
    entry = participation

    post deck_results_path, params: { deck_result: { result: "win", tournament_entry_id: entry.id, round: 1 } }, as: :json

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 1, json["round"]
    assert_equal entry.id, json["tournament_entry_id"]
    assert_equal 2, json["next_round"]
  end

  test "next_round follows the participation's highest round, not the round just posted" do
    entry = participation
    [ 1, 3 ].each { |round| @deck.deck_results.create!(result: "loss", tournament_entry: entry, round: round) }

    post deck_results_path, params: { deck_result: { result: "win", tournament_entry_id: entry.id, round: 4 } }, as: :json
    assert_equal 5, JSON.parse(response.body)["next_round"]

    post deck_results_path, params: { deck_result: { result: "win", tournament_entry_id: entry.id, round: 2 } }, as: :json
    assert_response :created
    assert_equal 5, JSON.parse(response.body)["next_round"], "a gap filled late does not move the next round back"
  end

  test "a result outside any participation answers no round and no next_round" do
    post deck_results_path, params: { deck_result: { result: "win", round: 3 } }, as: :json

    assert_response :created
    json = JSON.parse(response.body)
    assert json.key?("next_round") && json.key?("round")
    assert_nil json["next_round"]
    assert_nil json["round"]
    assert_nil @deck.deck_results.last.round
  end

  test "a bye with a leftover BO3 score, format and opponent is stored as a bye" do
    entry = participation

    post deck_results_path, params: { deck_result: {
      result: "bye", match_format: "bo3", score: "WW", archetype_id: archetypes(:ogerpon).id,
      tournament_entry_id: entry.id, round: 1
    } }, as: :json

    assert_response :created
    assert_equal "bye", JSON.parse(response.body)["result"]
    record = @deck.deck_results.last
    assert_equal [ "bye", nil, "bo1", nil ], [ record.result, record.score, record.match_format, record.archetype_id ]
  end

  test "a bye outside any participation is refused and writes nothing" do
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 2)

    assert_no_difference [ -> { DeckResult.count }, -> { DeckVersion.count } ] do
      post deck_results_path, params: { deck_result: { result: "bye" } }, as: :json
    end

    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)["errors"], "Result can only be a bye within a tournament participation"
  end

  private

  def participation
    @user.tournament_entries.create!(tournament: tournaments(:two), deck: @deck, deck_version: Decks::VersionSnapshot.call(@deck))
  end

  # A deck on v1 whose live list has since gained a card.
  def drift_the_deck
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 2)
    Decks::VersionSnapshot.call(@deck).tap do
      @deck.deck_cards.create!(card: cards(:doublade), quantity: 1)
    end
  end

  def deck_results_path
    "/api/decks/#{@deck.key}/results"
  end
end
