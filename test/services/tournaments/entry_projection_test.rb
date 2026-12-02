require "test_helper"

# Tournaments::EntryProjection reads a participation and hands SwissProjection plain numbers: the
# rounds are read from `round`, never from a count of results; the points from POINTS; and it says
# nothing at all where #272 cannot, once a placement is recorded, or once the event's day is over.
module Tournaments
  class EntryProjectionTest < ActiveSupport::TestCase
    EVENT_DAY = Date.new(2026, 11, 29)

    setup do
      @user = users(:one)
      @deck = decks(:one)
      @deck.deck_results.destroy_all
    end

    test "Stuttgart at 0-1: 5 wins in the 6 remaining, or 4 wins and a draw for 13, at 7/64" do
      entry = stuttgart_entry
      result(entry, 1, "loss")

      projection = project(entry)

      assert_equal 15, projection.swiss.safe_points
      assert_equal 0, projection.points
      assert_equal [ 0, 1, 0 ], projection.record
      assert_equal 1, projection.rounds_played
      assert_equal 6, projection.remaining
      assert_equal 5, projection.wins_needed
      assert_equal 13, projection.draw_alternative
      assert_equal Rational(7, 64), projection.probability
      assert_equal 50, projection.win_rate
      assert_nil projection.win_rate_error
    end

    test "Swiss points: a bye counts as a win, a timeout and a draw as a tie, a loss as nothing" do
      entry = stuttgart_entry
      result(entry, 1, "bye")
      result(entry, 2, "timeout")
      result(entry, 3, "draw")
      result(entry, 4, "loss")
      result(entry, 5, "win")

      projection = project(entry)

      assert_equal 3 + 1 + 1 + 0 + 3, projection.points
      assert_equal [ 2, 1, 2 ], projection.record
      assert_equal 5, projection.rounds_played
    end

    test "the rounds played are the highest round recorded, never the number of results" do
      entry = stuttgart_entry
      result(entry, 3, "win")

      projection = project(entry)

      assert_equal 3, projection.rounds_played
      assert_equal 4, projection.remaining
      assert_equal [ 1, 2 ], projection.missing_rounds
    end

    test "a gap is not guessed: no probability and no alternative, but the line is still there" do
      entry = stuttgart_entry
      result(entry, 1, "loss")
      result(entry, 3, "win")

      projection = project(entry)

      assert projection.gap?
      assert_equal [ 2 ], projection.missing_rounds
      assert_nil projection.probability
      assert_nil projection.draw_alternative
      assert_equal 15, projection.swiss.safe_points
    end

    test "rounds past the Swiss count are not Swiss rounds: counted aside, never in the points" do
      entry = stuttgart_entry
      (1..7).each { |round| result(entry, round, round <= 5 ? "win" : "loss") }
      result(entry, 8, "win")

      projection = project(entry)

      assert_equal 7, projection.rounds_played
      assert_equal 15, projection.points
      assert_equal 1, projection.extra_rounds
      assert projection.complete?
      assert_equal 0, projection.wins_needed
      assert_equal 1, projection.probability
    end

    test "the line out of reach answers zero wins of probability, and no alternative" do
      entry = stuttgart_entry
      (1..3).each { |round| result(entry, round, "loss") }

      projection = project(entry)

      assert_equal 5, projection.wins_needed
      assert_equal 4, projection.remaining
      assert_not projection.reachable?
      assert_equal 0, projection.probability
      assert_nil projection.draw_alternative
    end

    test "the draw alternative goes with the line when the line is out of reach, and on a gap" do
      entry = stuttgart_entry
      (1..2).each { |round| result(entry, round, "loss") }

      projection = project(entry)

      # 0-2: 5 wins needed in 5 — reachable, and 4 wins and a draw is 5 rounds too.
      assert_equal 13, projection.draw_alternative
      result(entry, 3, "loss")
      assert_nil project(entry).draw_alternative
    end

    test "nothing once a placement is recorded" do
      entry = stuttgart_entry(placement: 12)

      assert_nil project(entry)
    end

    test "shown on the event's own day and before it, gone the day after" do
      entry = stuttgart_entry

      assert project(entry, today: EVENT_DAY)
      assert project(entry, today: EVENT_DAY - 3)
      assert_nil project(entry, today: EVENT_DAY + 1)
    end

    test "nothing where #272 gives no rounds count: a League Cup projects, a Regional does not" do
      assert project(entry_at(league_challenge(tier: "league_cup"), participant_count: 121))
      assert_nil project(entry_at(league_challenge(tier: "regional"), participant_count: 121))
    end

    # The League Challenge table starts at 4 and has no upper end (513+ plays 10 rounds).
    test "nothing for a field below 4 or with no field at all" do
      assert_nil project(entry_at(league_challenge, participant_count: 3))
      assert_nil project(entry_at(league_challenge, participant_count: nil))
      assert project(entry_at(league_challenge, participant_count: 4))
      assert project(entry_at(league_challenge, participant_count: 227))
      assert_equal 10, project(entry_at(league_challenge, participant_count: 600)).rounds
    end

    # The 2025 season (ending 2025-08-31) has no sourced grid: #273 sourced 2026 and 2027 only.
    # It has no sourced Swiss rounds either, so the rounds are stubbed in: without that, the
    # rounds guard alone withholds the projection and this test would hold nothing about the grid.
    # The same event a day later is in the 2026 season and does project, which is what keeps
    # this test about the missing grid rather than about the date.
    test "nothing for a season with no sourced grid, which gives no paid depth" do
      entry = entry_at(league_challenge(date: Date.new(2025, 8, 31)), participant_count: 121).reload
      entry.define_singleton_method(:swiss_rounds) { 7 }
      assert_nil entry.paid_depth
      assert_nil EntryProjection.call(entry: entry, tournament: entry.tournament, today: Date.new(2025, 8, 31), win_rate: nil)

      sourced = entry_at(league_challenge(date: Date.new(2025, 9, 1)), participant_count: 121)
      assert project(sourced, today: Date.new(2025, 9, 1))
    end

    test "the win rate: blank is 50, a whole percentage 1..99 is taken, anything else is 50 with a sentence" do
      entry = stuttgart_entry
      result(entry, 1, "loss")

      assert_equal [ 50, nil ], rate(entry, nil)
      assert_equal [ 50, nil ], rate(entry, "  ")
      assert_equal [ 60, nil ], rate(entry, "60")
      assert_equal [ 60, nil ], rate(entry, " 60 ")
      assert_equal [ 1, nil ], rate(entry, "1")
      assert_equal [ 99, nil ], rate(entry, "99")
      [ "0", "100", "6.5", "-5", "abc", "60%", { "a" => "b" }, [ "60" ] ].each do |raw|
        assert_equal [ 50, EntryProjection::WIN_RATE_ERROR ], rate(entry, raw), raw.inspect
      end
      assert_equal Rational(729, 3125), project(entry, win_rate: "60").probability
    end

    test "a nested parameter, as the controller hands it over, is refused rather than raised" do
      entry = stuttgart_entry
      params = ActionController::Parameters.new(win_rate: { "a" => "b" })

      assert_equal EntryProjection::WIN_RATE_ERROR, project(entry, win_rate: params[:win_rate]).win_rate_error
    end

    test "the field is the event's division column, not the participation's own count" do
      profile = @user.tournament_profiles.create!(player_name: "Adult", player_id: "1999999", date_of_birth: Date.new(1990, 1, 1))
      event = league_challenge
      event.update!(masters_participant_count: 121)
      entry = TournamentEntry.create!(user: @user, tournament: event, deck: @deck, deck_version: deck_versions(:one),
                                      tournament_profile: profile, participant_count: 135)

      projection = project(entry)

      # 135 would be 8 rounds.
      assert_equal 7, projection.rounds
      assert_equal 121, projection.swiss.field
      assert_equal [ 9, 27 ], projection.swiss.safe_placements
    end

    test "a result past the Swiss rounds moves neither the points, the record, the rounds played nor the gaps" do
      entry = stuttgart_entry
      result(entry, 1, "loss")
      result(entry, 9, "win")

      projection = project(entry)

      assert_equal 0, projection.points
      assert_equal [ 0, 1, 0 ], projection.record
      assert_equal 1, projection.extra_rounds
      assert_equal 1, projection.rounds_played
      assert_equal 6, projection.remaining
      assert_equal [], projection.missing_rounds
    end

    test "wins needed rounds up, and a record past the line needs nothing at probability 1" do
      entry = stuttgart_entry
      result(entry, 1, "win")
      result(entry, 2, "draw")

      projection = project(entry)

      assert_equal 4, projection.points
      assert_equal 4, projection.wins_needed # 11 short: 3 wins are 9
      assert_equal 14, projection.draw_alternative

      (3..6).each { |round| result(entry, round, "win") }
      projection = project(entry)
      assert_equal 0, projection.wins_needed
      assert_equal 1, projection.probability
      assert_nil projection.draw_alternative
    end

    test "each guard alone: the same Stuttgart entry is shown until one input changes" do
      assert project(stuttgart_entry)
      assert_nil project(stuttgart_entry(placement: 40))
      assert_nil project(stuttgart_entry, today: EVENT_DAY + 1)
      # A paid depth but no Swiss rounds: the rounds guard alone.
      tiny = entry_at(league_challenge, participant_count: 3)
      assert_nil tiny.swiss_rounds
      assert tiny.paid_depth
      assert_nil project(tiny)
      # Rounds and depth are sourced for the same seasons, so no real event has rounds without a
      # depth: the depth guard alone needs a stub.
      no_depth = stuttgart_entry.reload
      no_depth.define_singleton_method(:paid_depth) { nil }
      assert_equal 7, no_depth.swiss_rounds
      assert_nil EntryProjection.call(entry: no_depth, tournament: no_depth.tournament, today: EVENT_DAY, win_rate: nil)
    end

    test "a win rate is read as a plain decimal whole number, never as Ruby would read a literal" do
      entry = stuttgart_entry

      assert_equal [ 60, nil ], rate(entry, "060")
      [ "0x3C", "1_0", "60abc", "6e1", "+60" ].each do |raw|
        assert_equal [ 50, EntryProjection::WIN_RATE_ERROR ], rate(entry, raw), raw
      end
    end

    test "the probability is an exact Rational of the typed rate" do
      entry = stuttgart_entry
      result(entry, 1, "loss")

      probability = project(entry, win_rate: "60").probability

      assert_kind_of Rational, probability
      assert_equal Rational(729, 3125), probability
    end

    test "the draw alternative goes when its total is out: League Challenge 32 has nothing below the line" do
      entry = entry_at(league_challenge, participant_count: 32)

      projection = project(entry)

      assert_equal 3, projection.wins_needed
      assert_nil projection.draw_alternative
    end

    test "the best possible total is every remaining round won" do
      entry = stuttgart_entry
      result(entry, 1, "loss")
      result(entry, 2, "loss")
      result(entry, 3, "draw")

      projection = project(entry)

      assert_not projection.reachable?
      assert_equal 13, projection.best_possible
    end

    test "nothing when no line exists, though no official field produces one" do
      entry = stuttgart_entry.reload

      assert EntryProjection.call(entry: entry, tournament: entry.tournament, today: EVENT_DAY, win_rate: nil)
      entry.define_singleton_method(:paid_depth) { 0 }

      assert_nil EntryProjection.call(entry: entry, tournament: entry.tournament, today: EVENT_DAY, win_rate: nil)
    end

    private

    def project(entry, today: EVENT_DAY, win_rate: nil)
      EntryProjection.call(entry: entry.reload, tournament: entry.tournament, today: today, win_rate: win_rate)
    end

    def rate(entry, raw)
      projection = project(entry, win_rate: raw)
      [ projection.win_rate, projection.win_rate_error ]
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
