module Tournaments
  module Entries
    # The participation page's projection (#274): the record that reaches the paid places, what
    # remains from the current one, and the chance of getting there at a typed win rate. Every
    # number is Tournaments::EntryProjection's; this only words them.
    #
    # The win rate is a GET form inside a Turbo Frame that advances the address, so asking again
    # reloads the frame alone — the page does not scroll — and a reload keeps the value.
    class ProjectionSection < ApplicationComponent
      include Phlex::Rails::Helpers::TurboFrameTag

      FRAME_ID = "entry_projection".freeze

      def initialize(projection:, tournament:, entry:)
        @projection = projection
        @swiss = projection.swiss
        @tournament = tournament
        @entry = entry
      end

      def view_template
        turbo_frame_tag(FRAME_ID, data: { turbo_action: "advance" }) do
          div(class: "tournament-projection") do
            h2 { "Projection (indicative)" }
            p(class: "form-hint") do
              "An ideal Swiss of #{@swiss.field} players over #{@swiss.rounds} rounds, paid down to " \
                "#{@swiss.paid_depth.ordinalize}. Draws, drops, byes and tiebreakers move the line: " \
                "a guide, not a promise."
            end

            div(class: "tournament-details") do
              row("Reaches the paid places") { line_text }
              row("Your record") { record_text }
              row("Still needed") { needed_text }
              row("Chance of reaching it") { chance } if asks_for_a_chance?
            end

            p(class: "form-hint") { extra_rounds_text } if @projection.extra_rounds.positive?
          end
        end
      end

      private

      # Only while there is something left to win, a known record to win it from and enough rounds
      # to do it: "out of reach" already says what a 0 % would.
      def asks_for_a_chance?
        !@projection.gap? && !@projection.complete? && @projection.wins_needed.positive? && @projection.reachable?
      end

      def row(label, &block)
        div(class: "data-table-row") do
          div(class: "data-table-cell") { label }
          div(class: "data-table-cell", &block)
        end
      end

      # "5-2 (15 pts), around 9th–27th. 13–14 pts is borderline; 4-3 (12 pts) is paid for about
      # 14 % of its bracket."
      def line_text
        wins = @swiss.safe_wins
        return "Every record: the paid places cover the whole field." if wins.zero?

        "#{swiss_record(wins)} (#{pts(@swiss.safe_points)}), around #{placements}. #{below_line_text}"
      end

      def placements
        first, last = @swiss.safe_placements
        first == last ? first.ordinalize : "#{first.ordinalize}–#{last.ordinalize}"
      end

      # Without a paid place left below the line, nothing under it is borderline and its bracket is
      # not paid at all — saying "about 0 %" beside "borderline" contradicted itself.
      def below_line_text
        below = @swiss.safe_wins - 1
        record = "#{swiss_record(below)} (#{pts(below * SwissProjection::WIN_POINTS)})"
        return "Nothing below it is paid: #{record} ranks behind every place the line fills." unless @swiss.room_below_line?

        "#{@swiss.safe_points - 2}–#{pts(@swiss.safe_points - 1)} is borderline; #{record} is paid for #{share_text} of its bracket."
      end

      def record_text
        wins, losses, ties = @projection.record
        played = @projection.rounds_played
        after = played.zero? ? "no round recorded yet" : "after round #{played}"
        "#{wins}-#{losses}-#{ties} (#{pts(@projection.points)}), #{after}"
      end

      def needed_text
        return gap_text if @projection.gap?

        needed = @projection.wins_needed
        remaining = @projection.remaining
        return "Swiss complete: #{pts(@projection.points)}, #{standing_word(@projection.points)}." if @projection.complete?
        return "Nothing: #{pts(@projection.points)} already reaches the line." if needed.zero?
        return out_of_reach_text(needed, remaining) unless @projection.reachable?

        text = "#{wins(needed)} in the #{rounds(remaining, remaining: true)}"
        alternative = @projection.draw_alternative
        return "#{text}." if alternative.nil?

        draws = needed == 1 ? "1 draw" : "#{wins(needed - 1)} and 1 draw"
        "#{text} — or #{draws} (#{pts(alternative)}, #{standing_word(alternative)})."
      end

      # The line is out of reach, but a total below it may not be: winning every round left still
      # makes 13 at Stuttgart's 0-2-1, which the first row calls borderline.
      def out_of_reach_text(needed, remaining)
        best = @projection.best_possible
        "Out of reach: #{wins(needed)} needed, #{rounds(remaining)} left. " \
          "Winning every one of them makes #{pts(best)}, #{standing_word(best)}."
      end

      def gap_text
        missing = @projection.missing_rounds
        subject = missing.one? ? "Round #{missing.first} has" : "Rounds #{missing.to_sentence} have"
        "#{subject} no result: record #{missing.one? ? 'it' : 'them'} to see what remains."
      end

      # One child for the cell: below the breakpoint a .data-table-cell is a space-between flex row,
      # which spread the figure, the form and the refusal across the card as three columns.
      def chance
        div(class: "tournament-projection-chance-block") do
          div do
            strong(class: "tournament-projection-chance") { percent(@projection.probability) }
            plain " at a #{@projection.win_rate} % match win rate"
          end
          win_rate_form
          p(class: "form-error") { @projection.win_rate_error } if @projection.win_rate_error
        end
      end

      def win_rate_form
        form(action: tournament_entry_path(@tournament, @entry), method: "get", class: "tournament-projection-form") do
          label(for: "win_rate", class: "form-label") { "Match win rate (%)" }
          input(type: "number", id: "win_rate", name: "win_rate", class: "form-input",
                value: @projection.win_rate, min: EntryProjection::WIN_RATE_RANGE.min,
                max: EntryProjection::WIN_RATE_RANGE.max, step: 1)
          button(type: "submit", class: "btn btn-secondary btn-sm") { "Compute" }
        end
      end

      def extra_rounds_text
        count = @projection.extra_rounds
        "#{count} #{count == 1 ? 'result' : 'results'} past round #{@swiss.rounds} " \
          "#{count == 1 ? 'is' : 'are'} not a Swiss round and not counted."
      end

      # A record of `wins` wins and no draw over the whole Swiss: "5-2".
      def swiss_record(wins) = "#{wins}-#{@swiss.rounds - wins}"

      def standing_word(points)
        case @swiss.standing(points)
        when :in then "in"
        when :borderline then "borderline"
        when :partly then "#{share_text} of its bracket paid"
        else "out"
        end
      end

      # "about 14 %", "less than 1 %" — the paid share of the bracket just below the line.
      # One decimal, except that a chance which is neither certain nor nil never reads 100.0 % or 0.0 %.
      def percent(probability)
        return "> 99.9 %" if probability < 1 && probability > Rational(999, 1000)
        return "< 0.1 %" if probability.positive? && probability < Rational(1, 1000)

        Kernel.format("%.1f %%", probability * 100)
      end

      # Never "about 0 %" nor "about 100 %": the bracket is below the line because some of it is
      # not paid, and a share above 99 % rounded up said the opposite.
      def share_text
        percent = @swiss.paid_share_below * 100
        return "less than 1 %" if percent < 1
        return "more than 99 %" if percent > 99

        "about #{percent.round} %"
      end

      def pts(points) = "#{points} pts"
      def wins(count) = count == 1 ? "1 win" : "#{count} wins"

      def rounds(count, remaining: false)
        noun = count == 1 ? "round" : "rounds"
        remaining ? "#{count} remaining #{noun}" : "#{count} #{noun}"
      end
    end
  end
end
