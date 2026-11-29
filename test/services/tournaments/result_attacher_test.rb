require "test_helper"

module Tournaments
  class ResultAttacherTest < ActiveSupport::TestCase
    setup do
      @deck = decks(:one)
      @entry = tournament_entries(:one)
      @noon = Time.zone.local(2026, 3, 14, 12)
    end

    # The selected results continue after the participation's highest round, in the order they
    # were played — the backfill's order — and not in the order their ids or the request give.
    test "attached results take the next rounds in played order, an undated one last" do
      held = [ 1, 2 ].map { |round| attached(@entry, round) }
      undated = free(played_at: nil)
      played_later = free(played_at: @noon + 1.hour)
      played_earlier = free(played_at: @noon)

      attached_count = ResultAttacher.call(entry: @entry,
        result_ids: [ played_later, undated, played_earlier ].map { |r| r.id.to_s })

      assert_equal 3, attached_count
      assert_equal [ 3, 4, 5 ], [ played_earlier, played_later, undated ].map { |r| r.reload.round }
      assert [ played_earlier, played_later, undated ].all? { |r| r.tournament_entry_id == @entry.id }
      assert_equal [ 1, 2 ], held.map { |r| r.reload.round }
    end

    test "a result already on another participation stays there, at its round" do
      other_entry = @deck.user.tournament_entries.create!(tournament: tournaments(:two), deck: @deck,
        deck_version: deck_versions(:one))
      elsewhere = attached(other_entry, 1)

      assert_equal 0, ResultAttacher.call(entry: @entry, result_ids: [ elsewhere.id ])

      elsewhere.reload
      assert_equal other_entry.id, elsewhere.tournament_entry_id
      assert_equal 1, elsewhere.round
    end

    test "a result of another deck is ignored" do
      foreign = deck_results(:two)

      assert_equal 0, ResultAttacher.call(entry: @entry, result_ids: [ foreign.id ])
      assert_nil foreign.reload.tournament_entry_id
    end

    private

    def attached(entry, round)
      @deck.deck_results.create!(result: "loss", played_at: @noon - 5.hours, tournament_entry: entry, round: round)
    end

    def free(played_at:)
      @deck.deck_results.create!(result: "win", played_at: played_at, deck_version: deck_versions(:one))
    end
  end
end
