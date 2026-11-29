require "test_helper"
require "open3"

# Tournaments::SwissProjection carries all of the arithmetic of #274, and is checked the way
# Decks::Odds::Deal is: in exact Rational arithmetic, against enumeration rather than against
# fixtures — every outcome of a real Swiss pairing on a small field, and every win/loss sequence of
# the remaining rounds. Every assertion is an equality, never an agreement to a tolerance.
module Tournaments
  class SwissProjectionTest < ActiveSupport::TestCase
    # Régio Stuttgart - Challenge 2: League Challenge, Masters field 121, 7 rounds, paid to 32nd.
    def stuttgart = SwissProjection.new(field: 121, rounds: 7, paid_depth: 32)

    test "Swiss points: win and bye 3, draw and timeout 1, loss 0, and nothing else" do
      assert_equal({ "win" => 3, "bye" => 3, "draw" => 1, "timeout" => 1, "loss" => 0 }, SwissProjection::POINTS)
      assert_equal DeckResult::RESULTS.sort, SwissProjection::POINTS.keys.sort,
        "every result a participation can carry needs its Swiss points"
    end

    test "the brackets of an ideal Swiss are N·C(R,k)/2^R, exactly" do
      swiss = stuttgart

      assert_equal Rational(121, 128), swiss.players_at(7)
      assert_equal Rational(121 * 7, 128), swiss.players_at(6)
      assert_equal Rational(121 * 21, 128), swiss.players_at(5)
      assert_equal Rational(121 * 35, 128), swiss.players_at(4)
      assert_equal 0, swiss.players_at(8)
      assert_equal 0, swiss.players_at(-1)
      assert_equal 121, (0..7).sum { |wins| swiss.players_at(wins) }
      assert_equal Rational(121 * 29, 128), swiss.at_least(5)
      assert_equal 121, swiss.at_least(0)
      assert_equal 0, swiss.at_least(8)
    end

    test "Stuttgart: 5-2 is the line, landing around 9th to 27th, and 4-3 is paid for 13.9 % of its bracket" do
      swiss = stuttgart

      assert_equal 5, swiss.safe_wins
      assert_equal 15, swiss.safe_points
      assert_equal [ 9, 27 ], swiss.safe_placements
      # (32 − 121·29/128) / (121·35/128) = (4096 − 3509) / 4235
      assert_equal Rational(587, 4235), swiss.paid_share_below
    end

    test "the line is the fewest wins whose whole bracket is paid, not the first bracket that touches the paid places" do
      # 8 players, 3 rounds: brackets 1 / 3 / 3 / 1, so at least 2 wins is 4 players.
      assert_equal 2, SwissProjection.new(field: 8, rounds: 3, paid_depth: 4).safe_wins
      # One place fewer and the 2-win bracket no longer fits whole.
      assert_equal 3, SwissProjection.new(field: 8, rounds: 3, paid_depth: 3).safe_wins
      assert_equal Rational(2, 3), SwissProjection.new(field: 8, rounds: 3, paid_depth: 3).paid_share_below
    end

    test "a bracket boundary exactly on a half rounds up, never to even" do
      # 24 players, 5 rounds: at least 4 wins is 24·6/32 = 9/2.
      swiss = SwissProjection.new(field: 24, rounds: 5, paid_depth: 8)

      assert_equal Rational(9, 2), swiss.at_least(4)
      assert_equal [ 2, 5 ], swiss.safe_placements
    end

    test "the bracket below the line is partly paid, never out, while any of it is: 96 % at a 48-player League Cup" do
      # League Cup 48: 6 rounds, paid to 16th (kicker 48 met, 80 not). 5-1 is 2nd–5th; at least 4
      # wins is 16.5 players, so the 4-2 bracket misses the paid places by half a player.
      swiss = SwissProjection.new(field: 48, rounds: 6, paid_depth: 16)

      assert_equal 5, swiss.safe_wins
      assert_equal Rational(43, 45), swiss.paid_share_below
      assert_equal :partly, swiss.standing(12)
      assert_equal :borderline, swiss.standing(13)
      assert_equal :out, swiss.standing(11)
    end

    test "a half on the line's upper boundary rounds up too: League Challenge 4 reads 2nd" do
      # 4 players, 3 rounds, paid to 2nd: 3-0 is half a player, so 2-1 starts at 2nd, not 1st.
      swiss = SwissProjection.new(field: 4, rounds: 3, paid_depth: 2)

      assert_equal Rational(1, 2), swiss.at_least(3)
      assert_equal [ 2, 2 ], swiss.safe_placements
    end

    test "a line whose bracket fills the paid places exactly leaves no share and nothing borderline below it" do
      # League Challenge 16: 5 rounds, paid to 8th, and at least 3 wins is exactly 8 players.
      swiss = SwissProjection.new(field: 16, rounds: 5, paid_depth: 8)

      assert_equal 3, swiss.safe_wins
      assert_equal 0, swiss.paid_share_below
      assert_not swiss.room_below_line?
      assert_equal :in, swiss.standing(9)
      assert_equal :out, swiss.standing(8)
      assert_equal :out, swiss.standing(7)
      assert_equal :out, swiss.standing(6) # 2-3: its bracket is not paid at all
      assert stuttgart.room_below_line?
    end

    test "the share below the line stays in [0, 1) on every official field, without a clamp" do
      { 3..8 => 3, 9..12 => 4, 13..32 => 5, 33..64 => 6, 65..128 => 7, 129..226 => 8 }.each do |fields, rounds|
        fields.each do |field|
          (1...field).each do |depth|
            share = SwissProjection.new(field: field, rounds: rounds, paid_depth: depth).paid_share_below
            next if share.nil?

            assert share >= 0 && share < 1, "field #{field}, depth #{depth}: #{share}"
          end
        end
      end
    end

    test "no line at all — a paid depth under the undefeated bracket — is out for every total" do
      swiss = SwissProjection.new(field: 8, rounds: 3, paid_depth: 0)

      assert_nil swiss.safe_wins
      assert_nil swiss.safe_points
      assert_nil swiss.safe_placements
      assert_equal :out, swiss.standing(9)
    end

    test "every record is paid when the paid places cover the field" do
      swiss = SwissProjection.new(field: 8, rounds: 3, paid_depth: 8)

      assert_equal 0, swiss.safe_wins
      assert_equal 0, swiss.safe_points
      assert_nil swiss.paid_share_below
      assert_equal :in, swiss.standing(0)
    end

    test "standing: at or above the line is in, strictly between the line and the bracket below is borderline, the rest out" do
      swiss = stuttgart

      assert_equal :in, swiss.standing(15)          # 5-2
      assert_equal :in, swiss.standing(21)          # 7-0
      assert_equal :borderline, swiss.standing(14)  # 4-1-2
      assert_equal :borderline, swiss.standing(13)  # 4-2-1
      assert_equal :partly, swiss.standing(12)      # 4-3, 14 % of its bracket paid
      assert_equal :out, swiss.standing(11)         # 3-2-2, behind the whole 4-3 bracket
      assert_equal :out, swiss.standing(0)
    end

    test "wins needed: the fewest wins that reach the line from the points so far, 0 once reached" do
      swiss = stuttgart

      assert_equal 5, swiss.wins_needed(0)   # 0-1
      assert_equal 5, swiss.wins_needed(1)   # one draw: 14 short, 4 wins are 13
      assert_equal 5, swiss.wins_needed(2)   # 13 short: 4 wins are 12
      assert_equal 4, swiss.wins_needed(3)
      assert_equal 4, swiss.wins_needed(4)   # 11 short: 3 wins are 9
      assert_equal 0, swiss.wins_needed(15)
      assert_equal 0, swiss.wins_needed(21)
    end

    test "the draw alternative lands on the line or just below it, whatever the points so far" do
      swiss = stuttgart

      assert_equal 13, swiss.draw_alternative(0)  # 4 wins and a draw from 0-1
      assert_equal 14, swiss.draw_alternative(1)
      assert_equal 15, swiss.draw_alternative(2)
      assert_nil swiss.draw_alternative(15)
      (0..14).each do |points|
        assert_not_equal :out, swiss.standing(swiss.draw_alternative(points)), "from #{points}"
      end
    end

    # The model claims that an ideal Swiss of 2^R players leaves exactly C(R, k) of them at k wins.
    # This plays the tournament: every round pairs players inside their score group, every match of
    # every round takes both outcomes, and every one of the resulting tournaments is counted.
    test "a real Swiss pairing on 4 and 8 players lands exactly on the brackets, whatever every match's outcome" do
      [ [ 4, 2 ], [ 8, 3 ] ].each do |field, rounds|
        swiss = SwissProjection.new(field: field, rounds: rounds, paid_depth: 1)
        expected = (0..rounds).map { |wins| swiss.players_at(wins) }
        outcomes = 0

        each_swiss(Array.new(field, 0), rounds) do |final|
          outcomes += 1
          tally = (0..rounds).map { |wins| final.count(wins) }
          assert_equal expected, tally, "#{field} players, #{rounds} rounds, final wins #{final}"
        end

        # (field / 2) matches a round, each with two outcomes.
        assert_equal 2**((field / 2) * rounds), outcomes
      end
    end

    test "Stuttgart at 0-1: P(5 wins in the 6 remaining) is 7/64, 729/3125 and 31.9 % at 50, 60 and 65 %" do
      assert_equal Rational(7, 64), SwissProjection.probability(wins_needed: 5, remaining: 6, win_rate: Rational(1, 2))
      assert_equal Rational(729, 3125), SwissProjection.probability(wins_needed: 5, remaining: 6, win_rate: Rational(3, 5))
      assert_equal Rational(4_084_223, 12_800_000),
        SwissProjection.probability(wins_needed: 5, remaining: 6, win_rate: Rational(13, 20))
    end

    test "the binomial equals the enumeration of every win/loss sequence of the remaining rounds" do
      [ Rational(1, 2), Rational(3, 5), Rational(13, 20), Rational(1, 100) ].each do |p|
        (0..5).each do |remaining|
          (-1..(remaining + 1)).each do |needed|
            enumerated = [ true, false ].repeated_permutation(remaining).sum do |sequence|
              wins = sequence.count(true)
              wins >= needed ? p**wins * (1 - p)**(remaining - wins) : 0
            end

            assert_equal enumerated, SwissProjection.probability(wins_needed: needed, remaining: remaining, win_rate: p),
              "p=#{p} remaining=#{remaining} needed=#{needed}"
          end
        end
      end
    end

    test "a probability is a Rational, never a Float" do
      assert_kind_of Rational, SwissProjection.probability(wins_needed: 5, remaining: 6, win_rate: Rational(1, 2))
      assert_kind_of Rational, SwissProjection.probability(wins_needed: 0, remaining: 6, win_rate: Rational(1, 2))
      assert_kind_of Rational, SwissProjection.probability(wins_needed: 7, remaining: 6, win_rate: Rational(1, 2))
    end

    # Loaded alone in a bare Ruby — no Rails, no Active Record, no model — and every public method
    # called: a reference to any constant of the app, Deck or Card included, is a NameError there.
    test "the arithmetic runs in a Ruby that has no Rails, no Active Record and no model loaded" do
      script = <<~RUBY
        require #{Rails.root.join("app/services/tournaments/swiss_projection.rb").to_s.inspect}
        abort "Rails loaded" if defined?(Rails) || defined?(ActiveRecord)
        s = Tournaments::SwissProjection.new(field: 121, rounds: 7, paid_depth: 32)
        values = [ s.players_at(5), s.at_least(5), s.safe_wins, s.safe_points, s.safe_placements, s.paid_share_below,
                   s.room_below_line?, s.wins_needed(0), s.draw_alternative(0), s.standing(13),
                   Tournaments::SwissProjection.probability(wins_needed: 5, remaining: 6, win_rate: Rational(1, 2)) ]
        print values.inspect
      RUBY
      output, status = Open3.capture2e(RbConfig.ruby, "--disable-gems", "-e", script)

      assert status.success?, output
      assert_equal "[(2541/128), (3509/128), 5, 15, [9, 27], (587/4235), true, 5, 13, :borderline, (7/64)]", output
    end

    private

    # Plays `rounds` rounds from `wins` (one entry per player), pairing inside score groups in
    # order, and yields every final win vector — one per combination of match outcomes.
    def each_swiss(wins, rounds, &block)
      return yield(wins) if rounds.zero?

      pairs = wins.each_index.group_by { |player| wins[player] }.values.flat_map { |group| group.each_slice(2).to_a }
      [ true, false ].repeated_permutation(pairs.size).each do |outcomes|
        after = wins.dup
        pairs.zip(outcomes) { |(first, second), first_wins| after[first_wins ? first : second] += 1 }
        each_swiss(after, rounds - 1, &block)
      end
    end
  end
end
