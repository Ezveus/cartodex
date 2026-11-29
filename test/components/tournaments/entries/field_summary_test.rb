require "test_helper"

module Tournaments
  module Entries
    class FieldSummaryTest < ActiveSupport::TestCase
      def summary(tier:, count:, division: nil, date: Date.new(2026, 11, 29))
        tournament = Tournament.new(tier: tier, date: date)
        FieldSummary.new(tournament: tournament, field: Tournament::DivisionField.new(count: count, division: division))
      end

      test "the Stuttgart Masters sentence" do
        assert_equal "Masters field 121 (from the event) → 7 Swiss rounds, no top cut. CP paid down to 32nd.",
          summary(tier: "league_challenge", count: 121, division: "masters").sentence
      end

      test "a field too small for Swiss rounds keeps the cut and the depth clauses" do
        assert_equal "No top cut. CP paid down to 1st.", summary(tier: "league_challenge", count: 3).structure
      end

      test "a League Cup prints its indicative cut" do
        assert_equal "7 Swiss rounds, Top 16 (indicative). CP paid down to 32nd.", summary(tier: "league_cup", count: 121).structure
      end

      test "a tier with no sourced CP table and no rounds prints the cut alone" do
        assert_equal "Top 8 (indicative).", summary(tier: "regional", count: 50).structure
      end

      test "the participation's own count is labelled without a division" do
        assert_equal "Field 40", summary(tier: "league_challenge", count: 40).field_label
      end
    end
  end
end
