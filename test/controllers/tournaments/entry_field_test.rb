require "test_helper"

module Tournaments
  # #272: every page that prints a participation's field reads TournamentEntry#division_field —
  # the event's column for the profile's division first, the entry's own count only as a
  # fallback. The fixture events record no division size, so every older test runs the fallback
  # branch alone; these set the columns and make the two numbers differ.
  class EntryFieldTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @user = users(:one)
      @entry = tournament_entries(:one) # ash, stored 512, placement 33, on tournaments(:one)
      @tournament = @entry.tournament   # 2026-03-14: ash (born 2014) is Junior there, Senior today
      sign_in @user
    end

    test "the entry page prints the event's division size, not the stored count" do
      @tournament.update!(junior_participant_count: 6, senior_participant_count: 8, masters_participant_count: 121)
      @entry.update_columns(placement: 5)

      get tournament_entry_path(@tournament, @entry)

      assert_select ".data-table-cell", text: "#5 / 6"
      assert_select ".data-table-cell", text: "Junior field 6 (from the event)"
      assert_select ".data-table-cell", text: "#5 / 512", count: 0
    end

    test "the entry page reads the event's field when nothing is stored, with the structure and the reference CP" do
      entry = entry_at(league_challenge(senior_participant_count: 8), profile: tournament_profiles(:misty),
                       participant_count: nil, placement: 4)

      get tournament_entry_path(entry.tournament, entry)

      assert_select ".data-table-cell", text: "#4 / 8"
      assert_select ".data-table-cell", text: "3 Swiss rounds, no top cut. CP paid down to 4th."
      assert_select ".data-table-cell", text: "— (reference: 10)"
    end

    test "a League Challenge shows no top cut whatever its field" do
      entry = entry_at(league_challenge, profile: nil, participant_count: 2000, placement: 1)

      get tournament_entry_path(entry.tournament, entry)

      assert_select ".data-table-cell", text: "10 Swiss rounds, no top cut. CP paid down to 32nd."
      assert_select ".data-table-cell", text: /Top \d/, count: 0
      assert_select ".data-table-cell", text: "— (reference: 15)"
    end

    test "an event of a season with no sourced table suggests nothing" do
      entry = entry_at(league_challenge(date: Date.new(2025, 8, 31)), profile: nil, participant_count: nil, placement: 1)

      get tournament_entry_path(entry.tournament, entry)

      assert_select ".data-table-cell", text: "—", minimum: 1
      assert_select ".data-table-cell", text: /reference/, count: 0
    end

    test "an event with nothing sourced prints a dash for its structure and the generic count hint" do
      worlds = Tournament.create!(name: "Worlds #{SecureRandom.hex(3)}", date: Date.new(2027, 8, 20), tier: "worlds", format: "expanded")
      entry = entry_at(worlds, profile: nil, participant_count: 700, placement: 1)

      get tournament_entry_path(worlds, entry)
      assert_select ".data-table-row", text: /Structure \(indicative\)/ do
        assert_select ".data-table-cell", text: "—"
      end

      get edit_tournament_entry_path(worlds, entry)
      assert_select ".form-hint", text: "Your age division's field. Asked only when the event does not record it."
      assert_select ".form-hint", text: "No sourced CP table for this event's season and tier — enter it by hand."
    end

    test "My tournaments prints the resolved field" do
      @tournament.update!(junior_participant_count: 6)
      @entry.update_columns(placement: 5)

      get mine_tournaments_path

      assert_select ".data-table-cell", text: "#5 / 6"
      assert_select ".data-table-cell", text: "#5 / 512", count: 0
    end

    test "the form shows the event's field for a resolving profile and keeps the input, hidden, in the DOM" do
      @tournament.update!(junior_participant_count: 6)

      get edit_tournament_entry_path(@tournament, @entry)

      ash, misty = tournament_profiles(:ash), tournament_profiles(:misty)
      assert_select "option[value='#{ash.id}'][data-field-summary^='Junior field 6 (from the event)']", count: 1
      assert_select "option[value='#{misty.id}'][data-field-summary]", count: 0, text: misty.player_name
      assert_select "option[value=''][data-field-summary]", count: 0
      assert_select "[data-entry-field-target=input][hidden] input[name='tournament_entry[participant_count]'][value='512']"
      assert_select "[data-entry-field-target=resolved]:not([hidden]) [data-entry-field-target=summary]",
        text: /\AJunior field 6 \(from the event\)/
    end

    test "the form asks for the count when the selected profile does not resolve" do
      @tournament.update!(senior_participant_count: 8) # ash is Junior there
      get edit_tournament_entry_path(@tournament, @entry)

      assert_select "[data-entry-field-target=input]:not([hidden]) input[name='tournament_entry[participant_count]']"
      assert_select "[data-entry-field-target=resolved][hidden]"
    end

    test "an update leaves the stored count alone and validates against the event's field" do
      @tournament.update!(junior_participant_count: 6)

      patch tournament_entry_path(@tournament, @entry), params: { tournament_entry: { placement: 7, participant_count: 512 } }

      assert_response :unprocessable_entity
      assert_includes response.body, "Junior field size recorded on the event (6)"
      assert_equal 512, @entry.reload.participant_count
    end

    # The select and the placement move live and the CP hint does not, so it names the saved
    # state it was computed from rather than reading as the answer for whatever is on screen.
    test "the form's reference CP names the saved placement and profile it describes" do
      entry = entry_at(league_challenge(masters_participant_count: 121, senior_participant_count: 8),
                       profile: tournament_profiles(:misty), participant_count: nil, placement: 4)

      get edit_tournament_entry_path(entry.tournament, entry)

      assert_select ".form-hint", text: "Reference CP as saved (4th place, Misty): 10 (indicative, editable)."
    end

    test "the form says when the event's season and tier have no sourced CP table" do
      @tournament.update!(date: Date.new(2025, 3, 14)) # a Regional of the 2025 season: nothing sourced
      get edit_tournament_entry_path(@tournament, @entry)

      assert_select ".form-hint", text: "No sourced CP table for this event's season and tier — enter it by hand."
    end

    test "the count input's hint words the stored count's structure" do
      entry = entry_at(league_challenge, profile: nil, participant_count: 40, placement: nil)

      get edit_tournament_entry_path(entry.tournament, entry)

      assert_select "[data-entry-field-target=input] .form-hint", text: "6 Swiss rounds, no top cut. CP paid down to 16th."
    end

    # A refused update re-renders with the posted profile id, a stranger's included. Neither the
    # field sentence nor the CP hint may describe that profile.
    test "a refused update with another member's profile reveals nothing about it" do
      stranger = TournamentProfile.create!(user: users(:two), player_name: "Stranger", player_id: "9000042",
                                           date_of_birth: Date.new(2016, 1, 1))
      entry = entry_at(league_challenge(junior_participant_count: 6, senior_participant_count: 8),
                       profile: tournament_profiles(:misty), participant_count: nil, placement: 4)

      patch tournament_entry_path(entry.tournament, entry), params: { tournament_entry: { tournament_profile_id: stranger.id } }

      assert_response :unprocessable_entity
      assert_not_includes response.body, "Junior field 6"
      assert_not_includes response.body, "Stranger"
      assert_select "[data-entry-field-target=input]:not([hidden])"
      assert_select ".form-hint", text: /Reference CP as saved/, count: 0
    end

    private

    def league_challenge(date: Date.new(2026, 11, 29), **counts)
      Tournament.create!(name: "Régio Stuttgart - Challenge #{SecureRandom.hex(3)}", date: date, tier: "league_challenge",
                         format: "expanded", **counts)
    end

    def entry_at(tournament, profile:, participant_count:, placement:)
      TournamentEntry.create!(user: @user, tournament: tournament, deck: decks(:one), deck_version: deck_versions(:one),
                              tournament_profile: profile, participant_count: participant_count, placement: placement)
    end
  end
end
