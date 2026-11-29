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

      assert_select ".data-table-cell", text: "No top cut. CP paid down to 32nd."
      assert_select ".data-table-cell", text: /Top \d/, count: 0
      assert_select ".data-table-cell", text: "— (reference: 15)"
    end

    test "an event of a season with no sourced table suggests nothing" do
      entry = entry_at(league_challenge(date: Date.new(2026, 8, 31)), profile: nil, participant_count: nil, placement: 1)

      get tournament_entry_path(entry.tournament, entry)

      assert_select ".data-table-cell", text: "—", minimum: 1
      assert_select ".data-table-cell", text: /reference/, count: 0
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
