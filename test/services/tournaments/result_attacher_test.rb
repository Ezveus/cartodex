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

    # On a played_at tie the earlier-created result goes first, whatever its id: created_at is the
    # backfill's second key, and the ids here run against it.
    test "a tie on played_at is broken by created_at, and the version is the participation's" do
      other_version = DeckVersion.create!(deck: @deck, effective_at: 1.day.ago, format: "standard",
        standard_pool: standard_pools(:twm_por))
      later_created = free(played_at: @noon, version: other_version)
      earlier_created = free(played_at: @noon, version: other_version)
      earlier_created.update_columns(created_at: later_created.created_at - 1.hour)
      assert_operator later_created.id, :<, earlier_created.id

      ResultAttacher.call(entry: @entry, result_ids: [ later_created.id, earlier_created.id ])

      assert_equal [ 1, 2 ], [ earlier_created, later_created ].map { |r| r.reload.round }
      assert_equal [ @entry.deck_version_id ] * 2, [ earlier_created, later_created ].map(&:deck_version_id)
    end

    # The highest round, not the number of results: with rounds 1 and 3 held, a count would hand
    # out 3 again and the UNIQUE index would refuse it.
    test "attaching after a gap continues from the highest round" do
      attached(@entry, 1)
      attached(@entry, 3)
      result = free(played_at: @noon)

      ResultAttacher.call(entry: @entry, result_ids: [ result.id ])

      assert_equal 4, result.reload.round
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

    def free(played_at:, version: deck_versions(:one))
      @deck.deck_results.create!(result: "win", played_at: played_at, deck_version: version)
    end
  end
end
