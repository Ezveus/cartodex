require "test_helper"

class DeckResultTest < ActiveSupport::TestCase
  setup do
    @deck = decks(:one)
  end

  test "defaults to bo1 match format" do
    result = @deck.deck_results.create!(result: "win", deck_version: deck_versions(:one))
    assert_equal "bo1", result.match_format
  end

  test "requires a valid match format" do
    result = @deck.deck_results.new(result: "win", match_format: "bo5")
    assert_not result.valid?
    assert_includes result.errors[:match_format], "is not included in the list"
  end

  test "rejects a malformed score" do
    result = @deck.deck_results.new(result: "win", match_format: "bo3", score: "XY")
    assert_not result.valid?
    assert_includes result.errors[:score], "is invalid"
  end

  test "rejects a score on a bo1 match" do
    result = @deck.deck_results.new(result: "win", match_format: "bo1", score: "WW")
    assert_not result.valid?
    assert_includes result.errors[:score], "is only valid for best-of-three matches"
  end

  test "normalizes score to uppercase" do
    result = @deck.deck_results.create!(match_format: "bo3", score: "ww", deck_version: deck_versions(:one))
    assert_equal "WW", result.score
  end

  test "result_from_score maps games to the overall result" do
    assert_equal "win", DeckResult.result_from_score("WW")
    assert_equal "loss", DeckResult.result_from_score("LL")
    assert_equal "win", DeckResult.result_from_score("WLW")
    assert_equal "timeout", DeckResult.result_from_score("WLT")
    assert_equal "draw", DeckResult.result_from_score("WLD")
    assert_nil DeckResult.result_from_score("WL")
    assert_nil DeckResult.result_from_score("W")
  end

  test "derives the overall result from a bo3 score, overriding a conflicting value" do
    result = @deck.deck_results.create!(result: "loss", match_format: "bo3", score: "WW", deck_version: deck_versions(:one))
    assert_equal "win", result.result
  end

  test "keeps the manual result for a bo3 with no score" do
    result = @deck.deck_results.create!(result: "draw", match_format: "bo3", deck_version: deck_versions(:one))
    assert_equal "draw", result.result
    assert_nil result.score
  end

  # Recording a result counts as working on the deck for /decks' "most recently updated" order.
  test "recording, editing and deleting a result each move the deck's updated_at" do
    deck = decks(:one)
    deck.update_columns(updated_at: 3.days.ago)

    travel_to(2.days.ago) { @result = deck.deck_results.create!(result: "win", deck_version: deck_versions(:one)) }
    assert_in_delta 2.days.ago, deck.reload.updated_at, 1.minute

    travel_to(1.day.ago) { @result.update!(result: "loss") }
    assert_in_delta 1.day.ago, deck.reload.updated_at, 1.minute

    @result.destroy!
    assert_in_delta Time.current, deck.reload.updated_at, 1.minute
  end

  # No fallback: the only automatic assignment is the entry's version, so a result nobody
  # placed on a version is refused rather than quietly filed on the latest.
  test "a result without a version is invalid" do
    result = @deck.deck_results.new(result: "win")

    assert_not result.valid?
    assert_includes result.errors[:deck_version], "must exist"
  end

  test "a result may not hang off another deck's version" do
    result = @deck.deck_results.new(result: "win", deck_version: deck_versions(:two))

    assert_not result.valid?
    assert_includes result.errors[:deck_version], "must belong to the same deck"
  end

  test "a result attached to a participation takes its version, whatever it was given" do
    v1 = deck_versions(:one)
    v2 = Decks::VersionSnapshot.call(@deck)
    entry = tournament_entries(:one)
    assert_equal v1, entry.deck_version, "sanity: the fixture entry is on v1"

    result = @deck.deck_results.create!(result: "win", tournament_entry: entry, round: 1, deck_version: v2)

    assert_equal v1, result.reload.deck_version
  end

  # --- rounds ------------------------------------------------------------------------------

  test "a result within a participation requires a positive round, unique to that participation" do
    entry = tournament_entries(:one)
    @deck.deck_results.create!(result: "win", tournament_entry: entry, round: 1)

    missing = @deck.deck_results.new(result: "win", tournament_entry: entry)
    assert_not missing.valid?
    assert_includes missing.errors[:round], "can't be blank"

    zero = @deck.deck_results.new(result: "win", tournament_entry: entry, round: 0)
    assert_not zero.valid?
    assert_includes zero.errors[:round], "must be greater than 0"

    taken = @deck.deck_results.new(result: "win", tournament_entry: entry, round: 1)
    assert_not taken.valid?
    assert_includes taken.errors[:round], "has already been taken"
  end

  # A round past the column's 64 bits used to reach the uniqueness query and raise RangeError — an
  # unrescued 500 on the edit form and the API. No event comes near MAX_ROUND.
  test "a round beyond MAX_ROUND is refused with a message, not raised" do
    entry = tournament_entries(:one)

    [ DeckResult::MAX_ROUND + 1, "99999999999999999999" ].each do |round|
      result = @deck.deck_results.new(result: "win", tournament_entry: entry, round: round)
      assert_not result.valid?
      assert_includes result.errors[:round], "must be less than or equal to #{DeckResult::MAX_ROUND}"
    end
  end

  # Unique per participation, not per deck: two events played with one deck both have a round 1.
  test "another participation of the same deck may use the same round" do
    @deck.deck_results.create!(result: "win", tournament_entry: tournament_entries(:one), round: 1)
    other = @deck.user.tournament_entries.create!(tournament: tournaments(:two), deck: @deck,
      deck_version: deck_versions(:one))

    second = @deck.deck_results.new(result: "loss", tournament_entry: other, round: 1)

    assert second.valid?, second.errors.full_messages.to_sentence
  end

  test "a result outside any participation drops the round it was given" do
    result = @deck.deck_results.create!(result: "win", round: 3, deck_version: deck_versions(:one))

    assert_nil result.reload.round
  end

  test "a bye outside any participation is refused" do
    result = @deck.deck_results.new(result: "bye", deck_version: deck_versions(:one))

    assert_not result.valid?
    assert_includes result.errors[:result], "can only be a bye within a tournament participation"
  end

  # The score is dropped before derive_result_from_score reads it, or "WW" would turn the bye into
  # a win; the opponent and the format are dropped rather than refused, since the form hides them.
  test "a bye drops a leftover BO3 score, its format and its opponent" do
    result = @deck.deck_results.create!(result: "bye", match_format: "bo3", score: "WW",
      archetype: archetypes(:ogerpon), tournament_entry: tournament_entries(:one), round: 1)

    result.reload
    assert_equal "bye", result.result
    assert_nil result.score
    assert_equal "bo1", result.match_format
    assert_nil result.archetype_id
  end

  # Highest + 1, not the lowest unused round: rounds 1 and 3 offer 4. A participation holding no
  # result is absent, and callers read it with fetch(id, 1).
  test "next_rounds offers each participation its highest round plus one" do
    entry = tournament_entries(:one)
    empty = @deck.user.tournament_entries.create!(tournament: tournaments(:two), deck: @deck, deck_version: deck_versions(:one))
    @deck.deck_results.create!(result: "win", tournament_entry: entry, round: 3)
    @deck.deck_results.create!(result: "loss", tournament_entry: entry, round: 1)

    next_rounds = DeckResult.next_rounds(@deck.deck_results.reload.to_a)

    assert_equal({ entry.id => 4 }, next_rounds)
    assert_not next_rounds.key?(empty.id)
  end

  # --- what the database refuses when validations are skipped ------------------------------

  test "the round CHECK refuses a round that is not positive" do
    result = attached_result

    error = assert_raises(ActiveRecord::StatementInvalid) { result.update_columns(round: 0) }
    assert_match "deck_results_round_within_participation", error.message
  end

  test "the round CHECK refuses a round left behind on a detached result" do
    result = attached_result

    error = assert_raises(ActiveRecord::StatementInvalid) { result.update_columns(tournament_entry_id: nil) }
    assert_match "deck_results_round_within_participation", error.message
  end

  test "the round CHECK refuses a tournament result with no round" do
    result = attached_result

    error = assert_raises(ActiveRecord::StatementInvalid) { result.update_columns(round: nil) }
    assert_match "deck_results_round_within_participation", error.message
  end

  test "the bye CHECK refuses a bye outside any participation" do
    result = attached_result

    error = assert_raises(ActiveRecord::StatementInvalid) do
      result.update_columns(result: "bye", tournament_entry_id: nil, round: nil)
    end
    assert_match "deck_results_bye_within_participation", error.message
  end

  test "the partial UNIQUE index refuses a second result in the same round of a participation" do
    attached_result
    other = @deck.deck_results.create!(result: "loss", tournament_entry: tournament_entries(:one), round: 2)

    error = assert_raises(ActiveRecord::RecordNotUnique) { other.update_columns(round: 1) }
    assert_match "deck_results.tournament_entry_id, deck_results.round", error.message
  end

  private

  def attached_result
    @deck.deck_results.create!(result: "win", tournament_entry: tournament_entries(:one), round: 1)
  end
end
