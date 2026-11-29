require "application_system_test_case"

# A bye logged through the deck page's modal (#275), end to end: the Bye button exists only once a
# participation is picked, picking it hides every field a bye does not carry, and the modal —
# which survives the save — offers the next round when it is opened again.
class ResultByeTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    login_as @user, scope: :user
    @deck = @user.decks.create!(name: "Honedge Box", standard_pool: standard_pools(:twm_por))
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 4)
    version = Decks::VersionSnapshot.call(@deck)
    @entry = @user.tournament_entries.create!(tournament: tournaments(:two), deck: @deck, deck_version: version,
      tournament_profile: tournament_profiles(:ash))
  end

  test "logs a bye in the participation's next round" do
    visit deck_path(@deck)
    click_button "Log Result"

    within "dialog.result-modal[open]" do
      assert_no_button "Bye"
      select @entry.picker_label, from: "deck_result[tournament_entry_id]"
      assert_field "deck_result[round]", with: "1"

      click_button "Bye"
      assert_no_field placeholder: "Search archetype..."
      assert_no_button "BO3"

      click_button "Save"
    end

    assert_no_selector "dialog.result-modal[open]"
    bye = @deck.deck_results.sole
    assert_equal [ "bye", @entry.id, 1 ], [ bye.result, bye.tournament_entry_id, bye.round ]

    click_button "Log Result"
    within "dialog.result-modal[open]" do
      select @entry.picker_label, from: "deck_result[tournament_entry_id]"
      assert_field "deck_result[round]", with: "2"
    end
  end
end
