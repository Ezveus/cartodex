# Which round of its participation a tournament result was, and room for a bye (#275).
#
# A result attached to a participation gets a round, numbered here 1..n per participation in the
# order the matches were played: played_at (a NULL sorts last), then created_at, then id. Measured on
# the development copy on 2026-11-29: 45 attached results over 10 participations, none with a NULL
# played_at, every participation numbered in the order it was played.
#
# The UNIQUE index is partial for the reason every partial index in this schema is: SQLite treats
# NULLs as distinct, so over the whole pair it would claim a uniqueness it does not check.
#
# The two CHECKs are for writes that skip DeckResult's validations (update_all, insert_all,
# update_column): a tournament result with no round, a round left on a result outside any
# participation, or a bye with no participation would each skew the Swiss projection (#274).
# The first one is why the backfill runs before it is added.
class AddRoundToDeckResults < ActiveRecord::Migration[8.1]
  def up
    add_column :deck_results, :round, :integer
    backfill

    add_index :deck_results, [ :tournament_entry_id, :round ], unique: true,
      where: "tournament_entry_id IS NOT NULL AND round IS NOT NULL",
      name: "index_deck_results_on_tournament_entry_id_and_round"
    add_check_constraint :deck_results, "(tournament_entry_id IS NULL AND round IS NULL) OR (tournament_entry_id IS NOT NULL AND round IS NOT NULL AND round > 0)",
      name: "deck_results_round_within_participation"
    add_check_constraint :deck_results, "result <> 'bye' OR tournament_entry_id IS NOT NULL",
      name: "deck_results_bye_within_participation"
  end

  def down
    remove_check_constraint :deck_results, name: "deck_results_bye_within_participation"
    remove_check_constraint :deck_results, name: "deck_results_round_within_participation"
    remove_index :deck_results, name: "index_deck_results_on_tournament_entry_id_and_round"
    remove_column :deck_results, :round
  end

  # Public so the test can run it against rows it built: CI loads the schema and never runs a
  # migration (see CreateDeckVersions#backfill).
  def backfill
    execute <<~SQL
      UPDATE deck_results
      SET round = (
        SELECT numbered.position FROM (
          SELECT id, ROW_NUMBER() OVER (
            PARTITION BY tournament_entry_id
            ORDER BY played_at IS NULL, played_at, created_at, id
          ) AS position
          FROM deck_results
          WHERE tournament_entry_id IS NOT NULL
        ) AS numbered
        WHERE numbered.id = deck_results.id
      )
      WHERE tournament_entry_id IS NOT NULL
    SQL
  end
end
