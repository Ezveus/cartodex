require "test_helper"
require Rails.root.join("db/migrate/20261129100000_add_round_to_deck_results.rb")

# CI loads the schema and never runs a migration, so the backfill is exercised here, against rows
# put back in the pre-migration shape: built through the model, then their rounds cleared with the
# CHECK that forbids it lifted for the length of the test. The suite's transactional fixtures roll
# the DDL back, as DeckVersionTest's backfill tests rely on.
class AddRoundToDeckResultsBackfillTest < ActiveSupport::TestCase
  setup do
    @deck = decks(:one)
    @entry = tournament_entries(:one)
    @other_entry = @deck.user.tournament_entries.create!(tournament: tournaments(:two), deck: @deck,
      deck_version: deck_versions(:one))
    @rounds_given = 0
  end

  test "numbers each participation's results by played_at, NULL last, then created_at, then id" do
    noon = Time.zone.local(2026, 3, 14, 12)
    # Created first, so the lowest id: a NULL played_at still sorts after every dated result.
    undated = attach(@entry, played_at: nil, created_at: noon)
    # Equal played_at, created_at against id order: the later-created, lower id goes second.
    created_late = attach(@entry, played_at: noon - 2.hours, created_at: noon + 2.hours)
    created_early = attach(@entry, played_at: noon - 2.hours, created_at: noon + 1.hour)
    # Equal played_at and created_at: id decides.
    tie_first = attach(@entry, played_at: noon - 1.hour, created_at: noon)
    tie_second = attach(@entry, played_at: noon - 1.hour, created_at: noon)
    # Highest id, played earliest: played_at outranks both created_at and id.
    played_first = attach(@entry, played_at: noon - 3.hours, created_at: noon + 3.hours)

    other_late = attach(@other_entry, played_at: noon + 1.hour, created_at: noon)
    other_early = attach(@other_entry, played_at: noon, created_at: noon)
    free = deck_results(:one)

    run_backfill

    assert_equal [ 1, 2, 3, 4, 5, 6 ],
      [ played_first, created_early, created_late, tie_first, tie_second, undated ].map { |r| r.reload.round }
    assert_equal [ 1, 2 ], [ other_early, other_late ].map { |r| r.reload.round },
      "each participation is numbered from 1, independently of the other"
    assert_nil free.reload.round
    assert_nil free.tournament_entry_id
  end

  private

  def attach(entry, played_at:, created_at:)
    @rounds_given += 1
    @deck.deck_results.create!(result: "win", tournament_entry: entry, round: @rounds_given,
      played_at: played_at).tap { |result| result.update_columns(created_at: created_at) }
  end

  def run_backfill
    connection = ActiveRecord::Base.connection
    connection.remove_check_constraint :deck_results, name: "deck_results_round_within_participation"
    DeckResult.update_all(round: nil)
    assert_equal [ nil ], DeckResult.distinct.pluck(:round), "sanity: every round is cleared"

    ActiveRecord::Migration.suppress_messages { AddRoundToDeckResults.new.backfill }
  end
end
