class DeckResult < ApplicationRecord
  # touch: recording a result counts as working on the deck for /decks' "most recently updated"
  # order — see DeckCard.
  belongs_to :deck, touch: true
  belongs_to :archetype, optional: true
  belongs_to :tournament_entry, optional: true
  # Required, with no fallback: a result nobody placed on a version is refused rather than
  # quietly filed on the latest one. The only automatic assignment is the participation's, below.
  belongs_to :deck_version

  # The four results that are a game played. Every matchup and win-rate figure counts these and
  # nothing else (Deck#result_counts is keyed on them).
  GAME_RESULTS  = %w[win loss draw timeout].freeze
  # A bye is a round won without an opponent: worth a win's Swiss points (#274), but not a game
  # played, so it carries no opponent, no score and no format, and is in no statistic.
  BYE           = "bye".freeze
  RESULTS       = (GAME_RESULTS + [ BYE ]).freeze
  # Far above any event — a Worlds' Swiss plus its top cut is under 20 — and far below the column's
  # 64 bits, which a pasted number would otherwise overflow into an unrescued RangeError.
  MAX_ROUND     = 99
  MATCH_FORMATS = %w[bo1 bo3].freeze
  GAME_OUTCOMES = %w[W L T D].freeze # per-game: win / loss / timeout / draw

  scope :games, -> { where.not(result: BYE) }
  scope :in_round_order, -> { order(:round, :id) }

  before_validation :normalize_score
  # Before derive_result_from_score, which would otherwise read a leftover BO3 score and turn the
  # bye into the win or loss it spells.
  before_validation :strip_bye
  before_validation :derive_result_from_score
  before_validation :inherit_entry_version
  before_validation :clear_round_outside_participation

  validates :result, presence: true, inclusion: { in: RESULTS }
  # A round is required on a tournament result and absent elsewhere (clear_round_outside_participation
  # sees to the second half). The partial UNIQUE index index_deck_results_on_tournament_entry_id_and_round
  # and the CHECK deck_results_round_within_participation are the guarantee; these are the readable
  # errors. Only on a participation of this deck: another deck's is refused by
  # entry_belongs_to_same_deck, and a round error beside it would only distract from it.
  validates :round, presence: true, if: :own_entry?
  validates :round, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_ROUND },
    allow_nil: true, if: :own_entry?
  # Only on a round the column can hold: past 64 bits the uniqueness query itself raises RangeError.
  validates :round, uniqueness: { scope: :tournament_entry_id }, if: -> { own_entry? && round_in_range? }
  validate :bye_within_participation
  validates :match_format, presence: true, inclusion: { in: MATCH_FORMATS }
  validates :score, format: { with: /\A[WLTD]{1,3}\z/ }, allow_blank: true
  validate :score_only_for_bo3
  validate :entry_belongs_to_same_deck
  validate :version_belongs_to_same_deck
  validate :version_matches_entry

  # Maps a per-game score string (e.g. "WW", "WLT") to the overall match result,
  # or nil when the score does not yet determine a winner.
  def self.result_from_score(score)
    games = score.to_s.chars
    return "draw"    if games.include?("D")
    return "timeout" if games.include?("T")
    return "win"     if games.count("W") >= 2
    return "loss"    if games.count("L") >= 2
    nil
  end

  # The round each participation's next result is offered: its highest round + 1, 1 when it has
  # none. Over results already loaded, so a page that preloads deck_results pays no query for it.
  # Highest + 1 rather than the lowest unused number: a gap is a round somebody forgot, and the
  # result being logged now is the one just played.
  def self.next_rounds(results)
    results.select(&:tournament_entry_id).group_by(&:tournament_entry_id)
      .transform_values { |group| group.filter_map(&:round).max.to_i + 1 }
  end

  def bye? = result == BYE

  def round_in_range? = round.is_a?(Integer) && round.between?(1, MAX_ROUND)

  private

  def normalize_score
    self.score = score.to_s.strip.upcase.presence
  end

  def derive_result_from_score
    return if score.blank? || match_format != "bo3"

    derived = self.class.result_from_score(score)
    self.result = derived if derived
  end

  # Dropped rather than refused: the forms hide these fields on a bye, but a hidden field still
  # posts — the edit form's archetype select keeps what was chosen before — and a refusal would
  # name a field the reader can no longer see.
  def strip_bye
    return unless bye?

    self.archetype = nil
    self.score = nil
    self.match_format = "bo1"
  end

  # Not refused: detaching a result, or clearing the edit form's tournament, would otherwise each
  # have to remember to send round: nil beside it.
  def clear_round_outside_participation
    self.round = nil if tournament_entry_id.nil?
  end

  # Backed by the CHECK deck_results_bye_within_participation.
  def bye_within_participation
    errors.add(:result, "can only be a bye within a tournament participation") if bye? && tournament_entry_id.nil?
  end

  def score_only_for_bo3
    errors.add(:score, "is only valid for best-of-three matches") if score.present? && match_format != "bo3"
  end

  # A participation says which list was played, so a match played there was played with it.
  # Every write path that attaches a result to an entry goes through here, except
  # Tournaments::EntriesController#attach_results, whose update_all writes both columns itself.
  #
  # Only a participation of this deck: another deck's is refused by entry_belongs_to_same_deck,
  # and inheriting its version would add a second error that only restates that one.
  def inherit_entry_version
    self.deck_version = tournament_entry.deck_version if own_entry?
  end

  def own_entry? = tournament_entry.present? && tournament_entry.deck_id == deck_id

  def version_belongs_to_same_deck
    return if deck_version.nil? || deck_id.nil?

    errors.add(:deck_version, "must belong to the same deck") if deck_version.deck_id != deck_id
  end

  # Cannot fail after inherit_entry_version has run. Kept so the invariant is a stated rule and
  # not only a side effect of a callback that a later edit might reorder or condition away.
  def version_matches_entry
    return if !own_entry? || deck_version_id.nil?

    errors.add(:deck_version, "must be its participation's version") if deck_version_id != tournament_entry.deck_version_id
  end

  # A match can only hang off a participation played with the same deck.
  def entry_belongs_to_same_deck
    return if tournament_entry.nil? || deck.nil?

    errors.add(:tournament_entry, "must belong to the same deck") if tournament_entry.deck_id != deck_id
  end
end
