require "test_helper"

# The participation page's projection (#274), as the reader sees it: the Stuttgart sentences, the
# win rate as a GET parameter, and nothing at all where there is nothing honest to project.
module Tournaments
  class EntryProjectionViewTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers
    include ActiveSupport::Testing::TimeHelpers

    EVENT_DAY = Date.new(2026, 11, 29)

    setup do
      @user = users(:one)
      @deck = decks(:one)
      @deck.deck_results.destroy_all
      sign_in @user
      travel_to Time.zone.local(2026, 11, 29, 14)
    end

    test "Stuttgart at 0-1: the line, the record, what remains and the chance at 50 %, marked indicative" do
      entry = stuttgart_entry
      result(entry, 1, "loss")

      get tournament_entry_path(entry.tournament, entry)

      assert_response :success
      assert_select "turbo-frame#entry_projection[data-turbo-action=advance] h2", text: "Projection (indicative)"
      assert_select cell, text: "5-2 (15 pts), around 9th–27th. 13–14 pts is borderline; " \
                                "4-3 (12 pts) is paid for about 14 % of its bracket."
      assert_select cell, text: "0-1-0 (0 pts), after round 1"
      assert_select cell, text: "5 wins in the 6 remaining rounds — or 4 wins and 1 draw (13 pts, borderline)."
      assert_select ".tournament-projection-chance", text: "10.9 %"
      assert_select "input[name=win_rate][value='50']"
    end

    test "the win rate is a GET parameter of the page" do
      entry = stuttgart_entry
      result(entry, 1, "loss")

      get tournament_entry_path(entry.tournament, entry, win_rate: 60)

      assert_select ".tournament-projection-chance", text: "23.3 %"
      assert_select "input[name=win_rate][value='60']"
      assert_select "form.tournament-projection-form[method=get][action=?]", tournament_entry_path(entry.tournament, entry)
    end

    test "a win rate out of range, or nested, is refused with a sentence and the page still answers" do
      entry = stuttgart_entry
      result(entry, 1, "loss")

      get tournament_entry_path(entry.tournament, entry, win_rate: 100)
      assert_response :success
      assert_select ".tournament-projection .form-error", text: EntryProjection::WIN_RATE_ERROR
      assert_select ".tournament-projection-chance", text: "10.9 %"

      get tournament_entry_path(entry.tournament, entry), params: { win_rate: { a: "b" } }
      assert_response :success
      assert_select ".tournament-projection .form-error", text: EntryProjection::WIN_RATE_ERROR
    end

    test "a gap names the missing round and offers no chance" do
      entry = stuttgart_entry
      result(entry, 1, "loss")
      result(entry, 3, "win")

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "Round 2 has no result: record it to see what remains."
      assert_select ".tournament-projection-chance", count: 0
      assert_select "input[name=win_rate]", count: 0
    end

    test "nothing once a placement is recorded, once the day is over, or for a Regional" do
      placed = stuttgart_entry(placement: 12)
      get tournament_entry_path(placed.tournament, placed)
      assert_select "#entry_projection", count: 0

      yesterday = entry_at(league_challenge(date: EVENT_DAY - 1), participant_count: 121)
      get tournament_entry_path(yesterday.tournament, yesterday)
      assert_select "#entry_projection", count: 0

      regional = entry_at(league_challenge(tier: "regional"), participant_count: 121)
      get tournament_entry_path(regional.tournament, regional)
      assert_select "#entry_projection", count: 0
    end

    test "the projection costs no query beyond the page without it" do
      entry = stuttgart_entry
      result(entry, 1, "loss")
      path = tournament_entry_path(entry.tournament, entry)

      # Warm: the first request after sign_in also reads the session's user, once.
      get path
      # Cached statements count too: a projection that re-read the results with the results table's
      # own SQL would be served by the query cache, and a count of real queries would not see it.
      with_projection = count_queries { get path }
      assert_select "#entry_projection", count: 1
      # The same page with the projection's first guard closed.
      entry.update_columns(placement: 40)
      without = count_queries { get path }

      assert_select "#entry_projection", count: 0
      assert_equal without, with_projection
    end

    test "the event's day is read in Paris: at 00:30 on the next day there, nothing" do
      entry = stuttgart_entry
      travel_to Time.utc(2026, 11, 29, 23, 30)

      get tournament_entry_path(entry.tournament, entry)

      assert_select "#entry_projection", count: 0
    end

    test "the projection sits between the participation's details and its results" do
      entry = stuttgart_entry
      result(entry, 1, "loss")

      get tournament_entry_path(entry.tournament, entry)

      order = css_select(".tournament-details, #entry_projection, .tournament-results").map do |node|
        node["id"] || node["class"]
      end
      # EventDetails, the participation's details, then the projection (whose own rows reuse the class)
      # and the results.
      assert_equal [ "tournament-details", "tournament-details", "entry_projection", "tournament-details",
                     "tournament-results" ], order
    end

    test "65 % reads 31.9 %, rounded rather than truncated" do
      entry = stuttgart_entry
      result(entry, 1, "loss")

      get tournament_entry_path(entry.tournament, entry, win_rate: 65)

      assert_select ".tournament-projection-chance", text: "31.9 %"
    end

    test "out of reach, a result past the Swiss rounds, and a complete Swiss each say so" do
      entry = stuttgart_entry
      (1..3).each { |round| result(entry, round, "loss") }
      result(entry, 8, "win")

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "Out of reach: 5 wins needed, 4 rounds left."
      assert_select ".tournament-projection .form-hint", text: "1 result past round 7 is not a Swiss round and not counted."
      assert_select ".tournament-projection-chance", count: 0

      (4..7).each { |round| result(entry, round, "win") }
      get tournament_entry_path(entry.tournament, entry)
      assert_select cell, text: "4-3-0 (12 pts), after round 7"
      assert_select cell, text: "Swiss complete: 12 pts, out."
    end

    private

    def cell = ".tournament-projection .data-table-cell"

    def count_queries(&block)
      count = 0
      counter = lambda do |*, payload|
        count += 1 unless payload[:name] == "SCHEMA"
      end
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
      count
    end

    def stuttgart_entry(placement: nil)
      entry_at(league_challenge, participant_count: 121, placement: placement)
    end

    def league_challenge(date: EVENT_DAY, tier: "league_challenge")
      Tournament.create!(name: "Régio Stuttgart - Challenge #{SecureRandom.hex(3)}", date: date, tier: tier,
                         format: "expanded")
    end

    def entry_at(tournament, participant_count:, placement: nil)
      TournamentEntry.create!(user: @user, tournament: tournament, deck: @deck, deck_version: deck_versions(:one),
                              tournament_profile: nil, participant_count: participant_count, placement: placement)
    end

    def result(entry, round, outcome)
      @deck.deck_results.create!(result: outcome, tournament_entry: entry, round: round)
    end
  end
end
