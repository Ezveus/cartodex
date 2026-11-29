# What one player did at one tournament: the deck they brought, the Play! Pokémon profile they
# played under, and how they finished. Private to its owner — the event it points at is public.
class TournamentEntry < ApplicationRecord
  belongs_to :user
  belongs_to :tournament
  belongs_to :deck
  belongs_to :tournament_profile, optional: true
  # Which list was played here. Required: Tournaments::EntriesController resolves it through
  # Decks::VersionResolver, and the entry's results inherit it (DeckResult#inherit_entry_version).
  belongs_to :deck_version
  # No `dependent:` — release_results below does what :nullify did, and what it could not: a
  # detached result loses its round, and a bye, which exists only inside a participation, goes.
  has_many :deck_results
  # :nullify, not :destroy — the opposite call from Tournament#standings, and for the reason the
  # two tables are separate at all: deleting my private participation must not erase a public row
  # other members read, only unlink it.
  has_one :standing, class_name: "TournamentStanding", dependent: :nullify

  # The event now carries a field size per division, and this column looks like a duplicate of
  # it. It is not derivable: an entry with no tournament_profile has no division, so there is
  # nothing on the event to read. Play! Pokémon ranks a placement against the size of *that
  # player's* age division, which is why the number is here at all — see CLAUDE.md.
  validates :participant_count, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :placement, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :championship_points, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validate :placement_within_participant_count
  validate :deck_belongs_to_user
  validate :tournament_profile_belongs_to_user
  validate :one_entry_per_player
  validate :deck_unchanged_while_results_attached
  validate :version_belongs_to_same_deck

  # after_update runs inside the save's transaction, so an entry and its results move together
  # or not at all. saved_change_to_*, not *_changed?: the latter is already false here.
  after_update :move_results_to_version, if: :saved_change_to_deck_version_id?
  before_destroy :release_results

  # The label both tournament pickers print — Decks::ResultModal and DeckResults::EditView —
  # kept here rather than in either of them for the reason Card#printing_label is: two callers
  # that spell one label by hand eventually spell it two ways. The player name is part of the
  # label, not decoration: entry uniqueness is per Play! Pokémon profile, so one deck can carry
  # two participations in one event, and "Name (date)" alone prints them identically.
  def picker_label
    base = "#{tournament.name} (#{I18n.l(tournament.date)})"
    return base if tournament_profile.nil?

    "#{base} — #{tournament_profile.player_name}"
  end

  # Who played this participation, as the catalog prints it beside the reader's badge. A
  # profile-less entry is named rather than skipped, so the names always match the count.
  NO_PROFILE_LABEL = "No profile".freeze

  def player_label
    tournament_profile&.player_name || NO_PROFILE_LABEL
  end

  # Indicative CP for this placement at the event's tier, or nil if not computable. The grid
  # lives on Tournament, beside the tier that keys it; the placement that looks it up is here.
  def suggested_championship_points
    return if placement.blank? || tournament.nil?

    Tournament::CP_REFERENCE.fetch(tournament.tier, [])
      .find { |range, _points| range.cover?(placement) }&.last
  end

  # Indicative standard top cut size for this division's field, or nil if not computable or if
  # the field size doesn't warrant a cut. participant_count is the size of *this player's*
  # division, not the event's attendance — Play! Pokémon ranks by age division.
  def standard_top_cut
    return if participant_count.blank?

    Tournament::TOP_CUT_BANDS.find { |range, _cut| range.cover?(participant_count) }&.last
  end

  private

  def placement_within_participant_count
    return if placement.blank? || participant_count.blank?

    errors.add(:placement, "can't be greater than the number of participants") if placement > participant_count
  end

  def version_belongs_to_same_deck
    return if deck_version.nil? || deck_id.nil?

    errors.add(:deck_version, "must belong to the same deck") if deck_version.deck_id != deck_id
  end

  # update_all skips DeckResult's callbacks, and nothing there needs to run: the results' version
  # is exactly what their entry's now is, which is the invariant version_matches_entry states.
  def move_results_to_version
    deck_results.update_all(deck_version_id: deck_version_id)
  end

  # Inside the destroy's transaction. update_all and delete_all skip DeckResult's callbacks; the
  # CHECKs deck_results_round_within_participation and deck_results_bye_within_participation are
  # what refuse a version of this that forgets the round or the byes. The bye's deck is touched by
  # nothing here: deleting a participation is not working on the deck.
  def release_results
    deck_results.where(result: DeckResult::BYE).delete_all
    deck_results.update_all(tournament_entry_id: nil, round: nil)
  end

  def deck_belongs_to_user
    return if deck.nil? || user.nil?

    errors.add(:deck, "must belong to the same user") if deck.user_id != user_id
  end

  def tournament_profile_belongs_to_user
    return if tournament_profile.nil? || user.nil?

    errors.add(:tournament_profile, "must belong to the same user") if tournament_profile.user_id != user_id
  end

  # DeckResult#entry_belongs_to_same_deck is the other half of "a match hangs off a
  # participation played with the same deck", and it is checked when the *result* is saved —
  # nothing re-checks it when the entry moves the deck underneath. Without this the update
  # succeeds and leaves every attached match invalid, listed on a page that names a deck they
  # do not belong to. Refusing rather than detaching keeps the decision with the user, the same
  # call Tournament#entries and TournamentProfile#tournament_entries make with
  # restrict_with_error: detaching would empty a match history nobody asked to empty.
  def deck_unchanged_while_results_attached
    return unless persisted? && deck_id_changed?
    return unless deck_results.exists?

    errors.add(:deck, "can't be changed while matches are attached to this participation")
  end

  # One rule, one method, one message — mirroring both partial unique indexes rather than
  # splitting them across two conditional `validates` calls a reader has to reassemble. The
  # profile-less branch is the one an index alone could not enforce: SQLite treats NULLs as
  # distinct, so a single index on (tournament_id, tournament_profile_id) would not see it.
  def one_entry_per_player
    return if tournament_id.blank? || user_id.blank?

    clash =
      if tournament_profile_id.present?
        TournamentEntry.where(tournament_id: tournament_id, tournament_profile_id: tournament_profile_id)
      else
        TournamentEntry.where(tournament_id: tournament_id, user_id: user_id, tournament_profile_id: nil)
      end
    clash = clash.where.not(id: id) if persisted?
    return unless clash.exists?

    errors.add(:tournament, "already has a participation for this player")
  end
end
