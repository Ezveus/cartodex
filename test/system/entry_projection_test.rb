require "application_system_test_case"

# #274: asking the projection again at another win rate reloads its Turbo Frame alone — the rest of
# the page is not replaced — and advances the address, so a reload keeps the value.
class EntryProjectionTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    deck = decks(:one)
    deck.deck_results.destroy_all
    # Today, whatever day the suite runs: the projection is gone once the event's day is over.
    tournament = Tournament.create!(name: "Régio Stuttgart - Challenge 2", date: Date.current,
                                    tier: "league_challenge", format: "expanded")
    @entry = TournamentEntry.create!(user: @user, tournament: tournament, deck: deck,
                                     deck_version: deck_versions(:one), participant_count: 121)
    deck.deck_results.create!(result: "loss", tournament_entry: @entry, round: 1)
    login_as @user, scope: :user
  end

  test "a new win rate updates the chance inside the frame and the address, and leaves the page in place" do
    visit tournament_entry_path(@entry.tournament, @entry)
    assert_selector ".tournament-projection-chance", text: "10.9 %"
    # A Turbo Drive visit replaces the body and takes this mark with it; a frame load does not.
    page.execute_script("document.querySelector('.page-header, h1').setAttribute('data-marker', 'kept')")

    fill_in "Match win rate (%)", with: "60"
    click_on "Compute"

    assert_selector ".tournament-projection-chance", text: "23.3 %"
    assert_selector "[data-marker=kept]"
    assert_current_path(/win_rate=60/)
  end
end
