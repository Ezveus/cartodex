module Tournaments
  module Entries
    # What one player's field means at one event, in words: "Masters field 121 (from the event)"
    # and "7 Swiss rounds, no top cut. CP paid down to 32nd." A plain object rather than a method
    # on one component because two places print it — the entry page, and the entry form, which
    # writes the sentence for every profile it offers onto that profile's <option> so the browser
    # only ever copies a sentence the server wrote. Every number comes from Tournament; this
    # only words what it is handed.
    class FieldSummary
      def initialize(tournament:, field:)
        @tournament = tournament
        @field = field
      end

      # "Masters field 121 (from the event)", or "Field 40" for the participation's own count.
      def field_label
        return "Field #{@field.count}" unless @field.from_event?

        "#{@field.division.capitalize} field #{@field.count} (from the event)"
      end

      # "7 Swiss rounds, no top cut. CP paid down to 32nd." — each clause only when the event's
      # season, tier and field allow it to be said, so an event nobody sourced a structure for
      # prints no cut clause rather than "no top cut". Empty when nothing can be said.
      def structure
        clauses = [ rounds_clause, cut_clause ].compact
        text = clauses.empty? ? nil : "#{clauses.join(', ').upcase_first}."
        depth = @tournament.paid_depth_for(@field.count)
        depth_text = depth && "CP paid down to #{depth.ordinalize}."
        [ text, depth_text ].compact.join(" ")
      end

      def sentence
        text = structure
        text.empty? ? field_label : "#{field_label} → #{text}"
      end

      private

      # "12 Swiss rounds (8 in phase one, phase two from 16 match points)" at a two-phase event,
      # "7 Swiss rounds" at a league tier.
      def rounds_clause
        two_phase = @tournament.two_phase_structure_for(@field.count)
        if two_phase
          return "#{two_phase.swiss_rounds} Swiss rounds" if two_phase.phase_two_threshold.nil?

          return "#{two_phase.swiss_rounds} Swiss rounds (#{two_phase.phase_one_rounds} in phase one, " \
            "phase two from #{two_phase.phase_two_threshold} match points)"
        end

        rounds = @tournament.swiss_rounds_for(@field.count)
        rounds && "#{rounds} Swiss rounds"
      end

      def cut_clause
        return unless @tournament.top_cut_known?(@field.count)

        cut = @tournament.top_cut_for(@field.count)
        return "no top cut" if cut.nil?
        if @tournament.asymmetrical_top_cut?
          # The cap says nothing to a field no larger than it.
          cap = Tournament::ASYMMETRICAL_TOP_CUT_MAX
          return @field.count > cap ? "top #{cut} (asymmetrical, at most #{cap})" : "top #{cut} (asymmetrical)"
        end

        "top #{cut} (indicative)"
      end
    end
  end
end
