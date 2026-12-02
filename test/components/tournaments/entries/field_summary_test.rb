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

      test "a League Cup prints its handbook cut" do
        assert_equal "7 Swiss rounds, top 8 (indicative). CP paid down to 32nd.", summary(tier: "league_cup", count: 121).structure
        assert_equal "5 Swiss rounds, top 4 (indicative). CP paid down to 8th.", summary(tier: "league_cup", count: 20).structure
      end

      test "a 2027 Regional with a 700-player Masters field prints both phases and its asymmetrical cut" do
        assert_equal "Masters field 700 (from the event) → 12 Swiss rounds (8 in phase one, phase two from 16 match points), " \
          "top 8 (asymmetrical, at most 16). CP paid down to 256th.",
          summary(tier: "regional", count: 700, division: "masters").sentence
      end

      test "a 2027 International prints the same two-phase structure as a Regional" do
        assert_equal "Masters field 700 (from the event) → 12 Swiss rounds (8 in phase one, phase two from 16 match points), " \
          "top 8 (asymmetrical, at most 16). CP paid down to 256th.",
          summary(tier: "international", count: 700, division: "masters").sentence
      end

      test "a field below every structure table keeps the depth clause alone" do
        %w[league_cup regional].each do |tier|
          assert_equal "CP paid down to 1st.", summary(tier: tier, count: 3).structure, tier
          assert_equal "Field 3 → CP paid down to 1st.", summary(tier: tier, count: 3).sentence, tier
        end
      end

      # The rounds are keyed on season like the cut: the 2025 season has no sourced structure and
      # no grid, so a League Challenge then says nothing past its field.
      test "a 2025-season League Challenge says nothing about its structure" do
        last_season = summary(tier: "league_challenge", count: 20, date: Date.new(2025, 8, 31))

        assert_equal "", last_season.structure
        assert_equal "Field 20", last_season.sentence
      end

      # Handbook Variant #2: 13–16 players play 4 rounds at a League Challenge, 5 at a League Cup.
      test "a League Challenge and a League Cup of 14 read their own round tables" do
        assert_match(/\A4 Swiss rounds, no top cut\./, summary(tier: "league_challenge", count: 14).structure)
        assert_match(/\A5 Swiss rounds, top 4 \(indicative\)\./, summary(tier: "league_cup", count: 14).structure)
      end

      test "a two-phase event below the phase-two line prints its rounds without phases" do
        assert_equal "7 Swiss rounds, top 6 (asymmetrical, at most 16). CP paid down to 16th.",
          summary(tier: "international", count: 50).structure
        assert_equal "3 Swiss rounds, no top cut. CP paid down to 4th.", summary(tier: "regional", count: 8).structure
        assert_equal "4 Swiss rounds, top 2 (asymmetrical). CP paid down to 4th.", summary(tier: "regional", count: 16).structure,
          "a cap of 16 says nothing to a field of 16"
        assert_equal "6 Swiss rounds, top 4 (asymmetrical, at most 16). CP paid down to 8th.", summary(tier: "regional", count: 17).structure
      end

      test "a 2026-season League Challenge reads its own season" do
        assert_equal "5 Swiss rounds, no top cut. CP paid down to 8th.",
          summary(tier: "league_challenge", count: 20, date: Date.new(2026, 3, 1)).structure
      end

      test "an event nobody sourced a structure for says nothing about a cut" do
        assert_equal "", summary(tier: "worlds", count: 300).structure
        assert_equal "Masters field 300 (from the event)", summary(tier: "worlds", count: 300, division: "masters").sentence
        assert_equal "", summary(tier: "regional", count: 200, date: Date.new(2025, 3, 1)).structure, "2025 season: no grid, no structure"
      end

      test "the participation's own count is labelled without a division" do
        assert_equal "Field 40", summary(tier: "league_challenge", count: 40).field_label
      end
    end
  end
end
