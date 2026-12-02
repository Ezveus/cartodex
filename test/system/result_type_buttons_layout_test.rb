require "application_system_test_case"

# Below the breakpoint the result buttons wrap two to a row. With a participation picked there are
# five of them (Bye is the fifth), and the fifth used to grow to the whole row: twice the size of
# the four above it. Pinned to 390px because the assertion is about widths at that size.
class ResultTypeButtonsLayoutTest < ApplicationSystemTestCase
  drive_at 390, 844

  setup do
    @user = users(:one)
    login_as @user, scope: :user
    @deck = @user.decks.create!(name: "Honedge Box", standard_pool: standard_pools(:twm_por))
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 4)
    version = Decks::VersionSnapshot.call(@deck)
    @entry = @user.tournament_entries.create!(tournament: tournaments(:two), deck: @deck, deck_version: version,
      tournament_profile: tournament_profiles(:ash))
  end

  test "the Bye button is as wide as the four other result buttons" do
    visit deck_path(@deck)
    click_button "Log Result"

    within "dialog.result-modal[open]" do
      select @entry.picker_label, from: "deck_result[tournament_entry_id]"
      assert_button "Bye"

      widths = page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll("dialog.result-modal[open] [data-match-result-target='resultButtons'] .result-type-btn"))
          .filter((button) => button.offsetParent !== null)
          .map((button) => Math.round(button.getBoundingClientRect().width))
      JS

      assert_equal 5, widths.size, widths.inspect
      assert_equal 1, widths.uniq.size, "every result button is one width: #{widths.inspect}"
    end
  end
end
