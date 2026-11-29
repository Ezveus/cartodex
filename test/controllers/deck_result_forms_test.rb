require "test_helper"

# The round and the bye as the results pages render them (#275). DeckResultsControllerTest holds
# the writes; this file holds what the edit form offers and what the results list prints.
class DeckResultFormsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = users(:one)
    @deck = decks(:one)
    @deck.update!(user: @user)
    @deck.deck_results.destroy_all
    @entry = tournament_entries(:one)
    sign_in @user
  end

  # On the edit form the result's own participation is offered the round the result already
  # holds, not the participation's next free one: picking it again after switching away must not
  # move the result to round 4. Any other participation is offered its own next round.
  test "the edit form offers the result's own round on its participation and the next round elsewhere" do
    [ 1, 2, 3 ].each { |round| @deck.deck_results.create!(result: "win", tournament_entry: @entry, round: round) }
    edited = @deck.deck_results.find_by!(round: 2)
    other = @user.tournament_entries.create!(
      tournament: tournaments(:one), deck: @deck, deck_version: deck_versions(:one),
      tournament_profile: tournament_profiles(:misty)
    )
    @deck.deck_results.create!(result: "loss", tournament_entry: other, round: 5)

    get edit_deck_deck_result_path(@deck, edited)

    assert_response :success
    assert_select "select[name='deck_result[tournament_entry_id]']", 1
    assert_select "select[name='deck_result[tournament_entry_id]'] option[value=?][data-next-round='2'][selected]", @entry.id.to_s
    assert_select "select[name='deck_result[tournament_entry_id]'] option[value=?][data-next-round='6']", other.id.to_s
    assert_select "input[type=number][name='deck_result[round]'][min='1'][value='2']"
  end

  test "the results list prints a dash for a bye's match and a Bye badge" do
    @deck.deck_results.create!(result: "bye", tournament_entry: @entry, round: 1)

    get deck_deck_results_path(@deck)

    assert_response :success
    row = css_select(".data-table-body .data-table-row").first
    cells = row.css(".data-table-cell")
    # Result and Match, the second and third columns of DeckResults::IndexView.
    assert_equal "Bye", cells[1].css("span.badge.badge-neutral").text
    assert_equal "—", cells[2].text.strip
  end
end
