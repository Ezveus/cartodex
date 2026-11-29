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
      # tier and the field allow it to be said.
      def structure
        clauses = []
        rounds = @tournament.swiss_rounds_for(@field.count)
        clauses << "#{rounds} Swiss rounds" if rounds
        cut = @tournament.top_cut_for(@field.count)
        clauses << (cut ? "Top #{cut} (indicative)" : "no top cut")

        text = "#{clauses.join(', ').upcase_first}."
        depth = @tournament.paid_depth_for(@field.count)
        depth ? "#{text} CP paid down to #{depth.ordinalize}." : text
      end

      def sentence
        "#{field_label} → #{structure}"
      end
    end
  end
end
