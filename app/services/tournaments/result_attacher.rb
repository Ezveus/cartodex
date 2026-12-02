module Tournaments
  # Attaches some of a deck's free results to one of its participations, numbering their rounds:
  # they take the participation's next free rounds (its highest + 1 onwards, DeckResult.next_rounds'
  # rule) in the order they were played — played_at with a NULL last, then created_at, then id, the
  # order AddRoundToDeckResults#backfill numbered the existing ones in. That order holds within one
  # attach only: a result attached later goes after the highest round even if it was played before
  # the others (a detached-then-reattached match moves to the end). The owner chose "next free
  # rounds" over renumbering the participation; the edit form corrects a round.
  #
  # Writes without callbacks, as the update_all it replaced did, so the version is written here
  # too (DeckResult#inherit_entry_version does not run). Serialized: two attaches to one
  # participation would otherwise both read the same highest round, and the second would hit the
  # UNIQUE index as an unrescued RecordNotUnique.
  #
  # Only results of the participation's own deck that belong to no participation yet are
  # attached; any other id is ignored, as before. Answers how many were attached.
  #
  # All or nothing past DeckResult::MAX_ROUND: update_all skips the validation that caps a round,
  # so a participation already at round 99 would otherwise take rounds 100 and up, which every
  # later edit of those results then refuses. RoundsExhausted is raised before anything is written.
  class ResultAttacher < ApplicationService
    PLAYED_ORDER = Arel.sql("played_at IS NULL, played_at, created_at, id")

    class RoundsExhausted < StandardError; end

    def initialize(entry:, result_ids:)
      @entry = entry
      @result_ids = Array(result_ids).map(&:to_i)
    end

    def call
      serialized_transaction do
        next_round = @entry.deck_results.maximum(:round).to_i + 1
        ids = @entry.deck.deck_results.where(id: @result_ids, tournament_entry_id: nil).order(PLAYED_ORDER).pluck(:id)
        raise RoundsExhausted if next_round + ids.size - 1 > DeckResult::MAX_ROUND

        ids.each_with_index do |id, offset|
          DeckResult.where(id: id).update_all(
            tournament_entry_id: @entry.id, deck_version_id: @entry.deck_version_id, round: next_round + offset
          )
        end
        ids.size
      end
    end
  end
end
