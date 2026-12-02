module Tournaments
  # What a participation still in progress needs to reach the paid places (#274): reads the
  # participation — its resolved field, its Swiss rounds and paid depth (#272), its results by round
  # (#275) — and hands Tournaments::SwissProjection plain integers. The only arithmetic here is
  # summing Swiss points; everything else is that class's.
  #
  # Answers nil whenever there is nothing honest to project: a placement is recorded, the event's
  # day is over, or #272 gives no rounds count or no paid depth. Nothing is stored — the win rate is
  # a GET parameter of the entry page.
  class EntryProjection < ApplicationService
    DEFAULT_WIN_RATE = 50
    WIN_RATE_RANGE = 1..99
    WIN_RATE_ERROR = "The win rate is a whole percentage between #{WIN_RATE_RANGE.min} and #{WIN_RATE_RANGE.max}: " \
                     "showing #{DEFAULT_WIN_RATE} %.".freeze

    Result = Data.define(
      :swiss, :points, :record, :rounds_played, :missing_rounds, :extra_rounds,
      :win_rate, :win_rate_error
    ) do
      def rounds = swiss.rounds
      def remaining = rounds - rounds_played
      def gap? = missing_rounds.any?
      def complete? = !gap? && remaining.zero?

      def wins_needed = swiss.wins_needed(points)
      def reachable? = wins_needed <= remaining

      # Printed beside the wins needed: at Stuttgart's 0-1, 4 wins and a draw make 13, borderline.
      # Needs as many rounds as the wins it replaces, so it goes when the line is out of reach, and
      # it goes when its total is out — a field whose line's bracket fills every paid place.
      def draw_alternative
        return if gap? || !reachable?

        total = swiss.draw_alternative(points)
        total if total && swiss.standing(total) != :out
      end

      # The most the remaining rounds can still make: every one of them won. What "out of reach"
      # still leaves — at Stuttgart's 0-2-1, 13 points, borderline.
      def best_possible = points + remaining * SwissProjection::WIN_POINTS

      # nil on a gap: the points of a forgotten round are unknown, so is the rest.
      def probability
        return if gap?

        SwissProjection.probability(wins_needed:, remaining:, win_rate: Rational(win_rate, 100))
      end
    end

    def initialize(entry:, tournament:, today:, win_rate:)
      @entry = entry
      @tournament = tournament
      @today = today
      @win_rate_param = win_rate
    end

    def call
      return if @entry.placement.present?
      return if @tournament.date.nil? || @tournament.date < @today

      rounds = @entry.swiss_rounds
      depth = @entry.paid_depth
      return if rounds.nil? || depth.nil?

      swiss = SwissProjection.new(field: @entry.field_size, rounds:, paid_depth: depth)
      # Reachable only past 32,768 players, where a 10-round League Challenge leaves more
      # undefeated players than its 32 paid places, and kept because every Result method below
      # reads the line.
      return if swiss.safe_wins.nil?

      build(swiss)
    end

    private

    def build(swiss)
      # Read as loaded: the controller preloads deck_results, so this costs no query.
      results = @entry.deck_results.to_a.select { |result| result.round.is_a?(Integer) }
      swiss_results = results.select { |result| result.round.between?(1, swiss.rounds) }
      played = swiss_results.map(&:round).max.to_i
      win_rate, error = parse_win_rate

      Result.new(
        swiss:,
        points: swiss_results.sum { |result| SwissProjection::POINTS.fetch(result.result) },
        record: record_of(swiss_results),
        rounds_played: played,
        missing_rounds: (1..played).to_a - swiss_results.map(&:round),
        extra_rounds: results.size - swiss_results.size,
        win_rate:,
        win_rate_error: error
      )
    end

    # W-L-T as Play! prints it: a bye is a win, a timeout a tie.
    def record_of(results)
      tally = results.map { |result| SwissProjection::POINTS.fetch(result.result) }.tally
      [ tally.fetch(3, 0), tally.fetch(0, 0), tally.fetch(1, 0) ]
    end

    # to_s first, the Decks::Odds::Combo rule: `?win_rate[a]=b` hands over Parameters and
    # `?win_rate[]=1` an Array, and neither may become a 500.
    def parse_win_rate
      raw = @win_rate_param.to_s.strip
      return [ DEFAULT_WIN_RATE, nil ] if raw.empty?

      value = raw.match?(/\A\d{1,3}\z/) ? raw.to_i : nil
      return [ value, nil ] if value && WIN_RATE_RANGE.cover?(value)

      [ DEFAULT_WIN_RATE, WIN_RATE_ERROR ]
    end
  end
end
