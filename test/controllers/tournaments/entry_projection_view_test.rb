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
      assert_select cell, text: /\A10\.9 % at a 50 % match win rate/
      assert_select "input[name=win_rate][value='50'][min='1'][max='99'][step='1']"
      # One block in the cell: below 768px a .data-table-cell is a space-between flex row, and three
      # children there were laid out as three columns.
      assert_select cell do |cells|
        chance_cell = cells.find { |node| node.at_css(".tournament-projection-chance") }
        assert_equal [ "tournament-projection-chance-block" ], chance_cell.element_children.map { |child| child["class"] }
        assert chance_cell.at_css(".tournament-projection-chance-block > form.tournament-projection-form")
      end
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
      assert_no_projection

      yesterday = entry_at(league_challenge(date: EVENT_DAY - 1), participant_count: 121)
      get tournament_entry_path(yesterday.tournament, yesterday)
      assert_no_projection

      regional = entry_at(league_challenge(tier: "regional"), participant_count: 121)
      get tournament_entry_path(regional.tournament, regional)
      assert_no_projection
    end

    # The win-rate form reloads the frame alone. A form left open past the event's day, or past a
    # placement recorded in another tab, must still find its frame — empty — in the response, or
    # Turbo replaces the section with "Content missing".
    test "a frame reload after the projection is gone answers the frame, empty" do
      entry = entry_at(league_challenge(date: EVENT_DAY - 1), participant_count: 121)

      get tournament_entry_path(entry.tournament, entry, win_rate: "60"), headers: { "Turbo-Frame" => "entry_projection" }

      assert_response :success
      assert_no_projection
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
      assert_select "#entry_projection .tournament-projection", count: 1
      # The same page with the projection's first guard closed.
      entry.update_columns(placement: 40)
      without = count_queries { get path }

      assert_no_projection
      assert_equal without, with_projection
    end

    # The process zone is UTC for this test: on a host already in Paris time, Date.today and
    # Date.current agree and a regression to the former would pass unseen (it did, on a CET host).
    test "the event's day is read in Paris: at 00:30 on the next day there, nothing" do
      entry = stuttgart_entry
      # Before travel_to, which computes the Date.today it stubs from the process zone.
      zone = ENV["TZ"]
      ENV["TZ"] = "UTC"
      travel_to Time.utc(2026, 11, 29, 23, 30)

      get tournament_entry_path(entry.tournament, entry)

      assert_no_projection
    ensure
      ENV["TZ"] = zone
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

      assert_select cell, text: "Out of reach: 5 wins needed, 4 rounds left. Winning every one of them makes 12 pts, about 14 % of its bracket paid."
      assert_select ".tournament-projection .form-hint", text: "1 result past round 7 is not a Swiss round and not counted."
      assert_select ".tournament-projection-chance", count: 0

      (4..7).each { |round| result(entry, round, "win") }
      get tournament_entry_path(entry.tournament, entry)
      assert_select cell, text: "4-3-0 (12 pts), after round 7"
      assert_select cell, text: "Swiss complete: 12 pts, about 14 % of its bracket paid."
    end

    test "out of reach is not the end while a borderline total is still possible" do
      entry = stuttgart_entry
      result(entry, 1, "loss")
      result(entry, 2, "loss")
      result(entry, 3, "draw")

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "Out of reach: 5 wins needed, 4 rounds left. Winning every one of them makes 13 pts, borderline."
    end

    test "a record already at the line needs nothing and is offered no chance" do
      entry = stuttgart_entry
      (1..5).each { |round| result(entry, round, "win") }

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "Nothing: 15 pts already reaches the line."
      assert_select ".tournament-projection-chance", count: 0
      assert_select "input[name=win_rate]", count: 0
    end

    test "one win short reads in the singular, and its alternative is a single draw" do
      entry = stuttgart_entry
      (1..4).each { |round| result(entry, round, "win") }

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "1 win in the 3 remaining rounds — or 1 draw (13 pts, borderline)."
    end

    test "several missing rounds are named together" do
      entry = stuttgart_entry
      result(entry, 1, "loss")
      result(entry, 4, "win")

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "Rounds 2 and 3 have no result: record them to see what remains."
    end

    test "before the first round: no round recorded yet, and the whole Swiss to play" do
      entry = stuttgart_entry

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "0-0-0 (0 pts), no round recorded yet"
      assert_select cell, text: "5 wins in the 7 remaining rounds — or 4 wins and 1 draw (13 pts, borderline)."
    end

    test "a line whose bracket fills every paid place leaves nothing borderline below it" do
      # League Challenge, 32 players: 5 rounds, paid to 16th; 3-2 fills 7th–16th exactly.
      entry = entry_at(league_challenge, participant_count: 32)

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "3-2 (9 pts), around 7th–16th. Nothing below it is paid: 2-3 (6 pts) ranks behind every place the line fills."
      assert_select cell, text: "3 wins in the 5 remaining rounds."
      assert_select cell, text: /borderline/, count: 0
    end

    test "a share under one per cent says so rather than rounding to 0 %" do
      # League Challenge, 220 players: 8 rounds, paid to 32nd; 6-2 ends at 31.8.
      entry = entry_at(league_challenge, participant_count: 220)

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "6-2 (18 pts), around 9th–32nd. 16–17 pts is borderline; 5-3 (15 pts) is paid for less than 1 % of its bracket."
    end

    test "a share above 99 per cent says so rather than rounding to 100 %" do
      # League Challenge, 222 players: 8 rounds, paid to 8th; 6-2's bracket is 99.65 % paid.
      entry = entry_at(league_challenge, participant_count: 222)

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "7-1 (21 pts), around 2nd–8th. 19–20 pts is borderline; 6-2 (18 pts) is paid for more than 99 % of its bracket."
    end

    test "a 48-player League Cup: a 4-2 out of reach of the line is 96 % paid, not out" do
      entry = entry_at(league_challenge(tier: "league_cup"), participant_count: 48)
      result(entry, 1, "loss")
      result(entry, 2, "loss")

      get tournament_entry_path(entry.tournament, entry)

      assert_select cell, text: "Out of reach: 5 wins needed, 4 rounds left. Winning every one of them makes 12 pts, " \
                                "about 96 % of its bracket paid."
    end

    private

    def cell = ".tournament-projection .data-table-cell"

    def assert_no_projection
      assert_select "turbo-frame#entry_projection", count: 1
      assert_select "turbo-frame#entry_projection *", count: 0
    end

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
