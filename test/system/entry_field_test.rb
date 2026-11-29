require "application_system_test_case"

# #272: the participation form follows the profile select without a reload — the event's field
# for a profile whose division size it records, the participant-count input otherwise — from
# sentences the server wrote onto the options.
class EntryFieldTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @entry = tournament_entries(:one) # ash, stored 512, on tournaments(:one)
    # 2026-03-14: ash (born 2014) is Junior there and Misty (born 2012) Senior, so the two
    # resolving options carry two different sentences.
    @entry.tournament.update!(junior_participant_count: 6, senior_participant_count: 8)
    login_as @user, scope: :user
  end

  test "switching the profile swaps the event's field and the count input, keeping the stored count" do
    visit edit_tournament_entry_path(@entry.tournament, @entry)

    assert_text "Junior field 6 (from the event)"
    assert_no_field "Number of participants"

    select tournament_profiles(:misty).player_name, from: "Tournament profile (optional)"
    assert_text "Senior field 8 (from the event)"
    assert_no_text "Junior field 6"
    assert_no_field "Number of participants"

    select "— None —", from: "Tournament profile (optional)"
    assert_field "Number of participants", with: "512"
    assert_no_text "(from the event)"

    select tournament_profiles(:ash).player_name, from: "Tournament profile (optional)"
    assert_text "Junior field 6 (from the event)"
    assert_no_field "Number of participants"
  end
end
