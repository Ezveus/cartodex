module Tournaments
  # The arithmetic of #274, and nothing else: given a division field, its Swiss rounds and the last
  # placement that still pays CP, which record reaches the paid places, and how likely the rounds
  # left are to get there. It never sees a participation, a result or the database — every input is
  # an integer and every answer a Rational — which is what lets swiss_projection_test.rb check it
  # against enumeration on a small field, the rule Decks::Odds::Deal follows
  # (docs/architecture/deck-odds.md). Tournaments::EntryProjection reads the participation and hands
  # this class plain numbers.
  #
  # The model is an ideal Swiss: no draws, no drops, no byes. Every round halves each score group,
  # so N players over R rounds leave N · C(R, k) / 2^R of them at k wins — exact when N = 2^R, a
  # proportional scaling otherwise. It is indicative by nature, and the page says so. See
  # docs/superpowers/specs/2026-11-29-participation-projection-design.md.
  class SwissProjection
    # Play! Pokémon Swiss points. A timeout is an unfinished match, a tie under the rules; a bye is
    # a round won without an opponent.
    POINTS = { "win" => 3, "bye" => 3, "draw" => 1, "timeout" => 1, "loss" => 0 }.freeze
    WIN_POINTS = 3

    attr_reader :field, :rounds, :paid_depth

    def initialize(field:, rounds:, paid_depth:)
      @field = field
      @rounds = rounds
      @paid_depth = paid_depth
    end

    # P(at least `wins_needed` wins in `remaining` matches), each won with probability `win_rate`
    # independently. Draws are not modelled: a match is won or it is not.
    def self.probability(wins_needed:, remaining:, win_rate:)
      return Rational(1) if wins_needed <= 0
      return Rational(0) if wins_needed > remaining

      (wins_needed..remaining).sum(Rational(0)) do |wins|
        binomial(remaining, wins) * win_rate**wins * (1 - win_rate)**(remaining - wins)
      end
    end

    def self.binomial(n, k)
      return 0 if k.negative? || k > n

      (1..k).reduce(1) { |product, i| product * (n - k + i) / i }
    end

    # Players an ideal Swiss leaves at exactly `wins` wins.
    def players_at(wins)
      Rational(field * self.class.binomial(rounds, wins), 2**rounds)
    end

    # Players at `wins` wins or more.
    def at_least(wins)
      (wins..rounds).sum(Rational(0)) { |count| players_at(count) }
    end

    # The fewest wins whose whole bracket lies within the paid places — the line. nil when not even
    # an undefeated record fits, which no field of the official tables produces.
    def safe_wins
      return @safe_wins if defined?(@safe_wins)

      @safe_wins = (0..rounds).find { |wins| at_least(wins) <= paid_depth }
    end

    def safe_points
      safe_wins && safe_wins * WIN_POINTS
    end

    # Where the line's bracket lands: just below the brackets above it, down to its own end.
    def safe_placements
      return if safe_wins.nil?

      [ at_least(safe_wins + 1).round + 1, at_least(safe_wins).round ]
    end

    # The share of the bracket just below the line that is still paid — 4-3 at Stuttgart, of which
    # the 32 paid places reach only the first few. In [0, 1) by construction, no clamp needed: the
    # line's own bracket ends at or above the paid depth, and the one below it ends past it. 0 when
    # the line's bracket fills the paid places exactly. nil when the line is 0 wins.
    def paid_share_below
      return if safe_wins.nil? || safe_wins.zero?

      (paid_depth - at_least(safe_wins)) / players_at(safe_wins - 1)
    end

    # Whether any paid place is left below the line's bracket. Without one, a total under the line
    # ranks behind a bracket that already fills the paid places, and nothing below the line is
    # borderline — measured on fields 4–600, League Challenge 4, 8 and 32 and League Cup 4, 8
    # and 128.
    def room_below_line?
      !safe_wins.nil? && safe_wins.positive? && at_least(safe_wins) < paid_depth
    end

    # Wins still needed, from `points`, to reach the line; 0 once it is reached.
    def wins_needed(points)
      missing = safe_points - points
      missing.positive? ? (missing + WIN_POINTS - 1) / WIN_POINTS : 0
    end

    # One win fewer than #wins_needed and one draw: the total it reaches — the line itself or one of
    # the two totals just below it, whatever the points so far (13 at Stuttgart's 0-1). nil when no
    # win is needed. Its standing is #standing's to say: borderline only with room below the line.
    def draw_alternative(points)
      needed = wins_needed(points)
      return if needed.zero?

      points + (needed - 1) * WIN_POINTS + 1
    end

    # A final Swiss total, read against the line: at or above it `:in`; strictly between it and the
    # bracket below `:borderline` (4-2-1 at Stuttgart) while a paid place is left below the line;
    # exactly that bracket's total `:partly` while some of it is paid (4-3 at Stuttgart, 14 %; 4-2
    # at a 48-player League Cup, 96 % — calling that "out" beside "96 % paid" contradicted the
    # page); otherwise `:out`. No line at all (safe_wins nil) is `:out` for every total.
    def standing(points)
      return :out if safe_points.nil?
      return :in if points >= safe_points
      return :out unless room_below_line?
      return :borderline if points > safe_points - WIN_POINTS
      return :partly if points == safe_points - WIN_POINTS

      :out
    end
  end
end
