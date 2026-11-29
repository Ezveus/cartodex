# One real-world tournament, shared by everybody who attended it. Any member may catalogue an
# event; only its creator (or an admin) corrects it afterwards. What a given player did there
# is a TournamentEntry.
class Tournament < ApplicationRecord
  include NameNormalizable

  belongs_to :created_by, class_name: "User", optional: true
  # A tournament is played under the format legal on its date, which is not the same as "the
  # newest set exists" — a set is tournament-legal about two weeks after release. The form
  # pre-fills this from the date; it stays editable.
  belongs_to :standard_pool, optional: true
  # restrict_with_error, unlike Archetype's :nullify: another member's participation must not
  # vanish because the creator of the catalog entry decided to delete it.
  has_many :entries, class_name: "TournamentEntry", dependent: :restrict_with_error
  # :destroy, unlike :entries' restrict_with_error, and the difference is the whole point of the
  # split: an entry is somebody's private record of having been there, a standing is a line of the
  # event's own public sheet. Deleting the event takes the sheet with it — and still refuses while
  # any participation survives.
  has_many :standings, class_name: "TournamentStanding", dependent: :destroy
  # Which event a field-list import is for, so the event page can list the reader's imports in
  # flight *here* rather than everywhere. :nullify, not :destroy: an Import is the member's own
  # record of work they asked for, and it outlives its subject the way a deck import already
  # outlives the deck. Declared after :entries, whose restrict_with_error runs first and aborts
  # the whole destroy anyway.
  has_many :imports, dependent: :nullify

  enum :format, { standard: "standard", glc: "glc", expanded: "expanded", other: "other" }, validate: true
  enum :tier, {
    league_challenge: "league_challenge",
    league_cup: "league_cup",
    regional: "regional",
    international: "international",
    worlds: "worlds",
    other: "other"
  }, validate: true, prefix: true

  FORMAT_LABELS = Deck::FORMAT_LABELS

  TIER_LABELS = {
    "league_challenge" => "League Challenge",
    "league_cup" => "League Cup",
    "regional" => "Regional / Special Championship",
    "international" => "International Championship",
    "worlds" => "World Championship",
    "other" => "Other"
  }.freeze

  # Championship Point payouts, per Play! Pokémon season and tournament tier, each band written
  # as [placements, points, kicker]. Below 1st place a band pays only when the player's *age
  # division* holds at least `kicker` players — without the kicker any table answers "6th = 8 CP"
  # for a 12-player division, which pays nothing. Keyed on the season because the tables change
  # every season and an event from last season must keep last season's answer
  # (#season_year, the TournamentProfile rule).
  #
  # No source, no suggestion: a (season, tier) pair absent from here answers nil, never a guess,
  # which is today every Regional, International, Worlds and `other` event and every event before
  # 2026-09-01. Filling a gap (#273) is a data-only change — add the rows, nothing reads them by
  # name. Source: https://championships.pokemon.com/en-us/about/league-challenges-and-league-cup,
  # confirmed 2026-11-29.
  #
  # Read by #championship_points_for and #paid_depth_for.
  CP_GRIDS = {
    2027 => {
      "league_challenge" => [
        [ 1..1, 15, 0 ], [ 2..2, 12, 4 ], [ 3..4, 10, 8 ], [ 5..8, 8, 14 ], [ 9..16, 6, 25 ],
        [ 17..32, 4, 48 ]
      ],
      "league_cup" => [
        [ 1..1, 50, 0 ], [ 2..2, 40, 4 ], [ 3..4, 32, 8 ], [ 5..8, 25, 17 ], [ 9..16, 20, 48 ],
        [ 17..32, 16, 80 ], [ 33..64, 13, 128 ]
      ]
    }
  }.freeze

  # Official Swiss rounds by division field. Printed for the two league tiers only: the larger
  # events run their own structure, which nothing here has sourced (#273).
  SWISS_ROUNDS = [
    [ 4..8, 3 ], [ 9..12, 4 ], [ 13..20, 5 ], [ 21..32, 5 ], [ 33..64, 6 ], [ 65..128, 7 ],
    [ 129..226, 8 ]
  ].freeze
  SWISS_ROUND_TIERS = %w[league_challenge league_cup].freeze

  # One player's field size, resolved: `division` names the event's column it was read from
  # ("masters"), or is nil when the number is the participation's own fallback count. Built by
  # #division_field_for and TournamentEntry#division_field.
  DivisionField = Data.define(:count, :division) do
    def from_event? = !division.nil?
  end

  # Standard Play! Pokémon top cut size by division field (indicative only, unverified: #273).
  # Never read for a League Challenge, which is Swiss only — see #top_cut_for.
  TOP_CUT_BANDS = [
    [ 1..8, nil ],
    [ 9..16, 4 ],
    [ 17..64, 8 ],
    [ 65..226, 16 ],
    [ 227..1024, 32 ],
    [ 1025..Float::INFINITY, 64 ]
  ].freeze

  # The event's field size per age division. On the event rather than on each standing, because
  # two players in one division at one event are ranked against the same number — unlike
  # TournamentEntry#participant_count, which survives beside these (see the note there).
  # "open" is not an age division — it is what an online event's standings carry, and its field
  # size needs a column here for the same reason the other three do: this Hash is what
  # TournamentStanding#placement_within_division_field reads, and a division absent from it caps
  # a placement against nothing. The online source is in fact the first to publish an attendance
  # at all, so this is the first of the four that is ever written.
  DIVISION_COUNT_COLUMNS = {
    "junior" => :junior_participant_count,
    "senior" => :senior_participant_count,
    "masters" => :masters_participant_count,
    "open" => :open_participant_count
  }.freeze

  # The catalog prints format_label, which for a Standard event names the pool, and
  # StandardPool#name reads both of its bounds — so preloading the pool alone still costs two
  # queries per distinct pool. Deliberately a twin of Deck.with_standard_pool rather than a
  # shared concern: two call sites do not justify one, and a third model would be the moment.
  scope :with_standard_pool, -> { includes(standard_pool: [ :first_card_set, :last_card_set ]) }

  # The public catalog is events members attend. An online event is catalogued because a standing
  # needs a Tournament, not because anybody went to it, and one archetype's leaderboard is 20 of
  # them — so every listing surface reads `catalogued`, and only the archetype pages' aggregates
  # see all of them. Written as a scope rather than repeated as a `where` at each call site
  # because there are three of them and a fourth is what would silently reintroduce the pile.
  scope :catalogued, -> { where(online: false) }

  validates :name, presence: true
  validates :date, presence: true
  validates :other_format_name, presence: true, if: :other?
  validates :standard_pool, presence: true, if: :standard?
  validates :junior_participant_count, :senior_participant_count, :masters_participant_count,
    :open_participant_count,
    numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validate :name_and_date_are_unique

  # NameNormalizable normalizes in a before_save, which is too late for the uniqueness check
  # below to see the value it must compare. Running it before_validation as well is idempotent,
  # and it is what makes the validation and the UNIQUE index agree byte for byte.
  before_validation :normalize_name
  before_validation :clear_inapplicable_classification

  # Human-readable format label. For the "other" format the user-supplied name
  # takes precedence when present; for Standard the pool is named, since
  # "Standard" alone does not identify a card pool.
  def format_label
    return other_format_name if other? && other_format_name.present?

    base = FORMAT_LABELS.fetch(format, format.to_s.humanize)
    return base unless standard? && standard_pool

    "#{base} (#{standard_pool.name})"
  end

  def tier_label
    TIER_LABELS.fetch(tier, tier.to_s.humanize)
  end

  # The size of one age division's field, or nil when nobody has typed it in. Keyed on the
  # division *name* so a standing can ask with its own column value whatever its type.
  def participant_count_for(division)
    column = DIVISION_COUNT_COLUMNS[division.to_s]
    column && public_send(column)
  end

  # The Play! Pokémon season this event belongs to, named after the year it ends in.
  def season_year
    TournamentProfile.current_season_year(date)
  end

  # This event's CP table, or nil when nobody has sourced one for its (season, tier).
  def cp_grid
    return if date.nil?

    CP_GRIDS.dig(season_year, tier)
  end

  # The CP a placement earns in a division of `field` players. nil when there is no grid, or
  # when the answer depends on a field nobody knows. A placement is itself a lower bound of its
  # field, so a kicker no higher than the placement is met whatever the field — 1st place, whose
  # kicker is 0, is the one such band in the 2027 tables. A kicker not met pays 0, never the
  # band's points, and a placement below the last band pays 0 whatever the field.
  def championship_points_for(placement, field)
    grid = cp_grid
    return if grid.nil? || placement.blank?

    _range, points, kicker = grid.find { |range, _points, _kicker| range.cover?(placement) }
    return 0 if points.nil?

    known = field || placement
    return points if known >= kicker
    return 0 if field

    nil
  end

  # The last placement still paid in a division of `field` players: the end of the deepest band
  # whose kicker the field meets. nil without a grid or a field.
  def paid_depth_for(field)
    grid = cp_grid
    return if grid.nil? || field.nil?

    grid.select { |_range, _points, kicker| field >= kicker }.map { |range, _points, _kicker| range.end }.max
  end

  # Swiss rounds for a division of `field` players, at a league tier only; nil outside the
  # official table's 4–226.
  def swiss_rounds_for(field)
    return if field.nil? || SWISS_ROUND_TIERS.exclude?(tier)

    SWISS_ROUNDS.find { |range, _rounds| range.cover?(field) }&.last
  end

  # Indicative top cut for a division of `field` players. A League Challenge has none whatever
  # its field.
  def top_cut_for(field)
    return if field.nil? || tier_league_challenge?

    TOP_CUT_BANDS.find { |range, _cut| range.cover?(field) }&.last
  end

  # The field this event recorded for `profile`'s age division, or nil when it cannot say: no
  # profile, a profile with no date of birth, or a division whose size nobody typed in. The
  # division is asked on the event's date, not today's — it is fixed for a whole season.
  def division_field_for(profile)
    return if profile.nil? || date.nil?

    division = profile.division(on: date)&.to_s
    count = division && participant_count_for(division)
    count && DivisionField.new(count:, division:)
  end

  private

  def clear_inapplicable_classification
    self.other_format_name = nil unless other?
    self.standard_pool_id = nil unless standard?
  end

  # The readable half of the (name_normalized, date) UNIQUE index — the same division of
  # labour as (set_name, set_number) on Card. The error is added to :name rather than to
  # :name_normalized, which is a column no user has ever heard of, and TournamentsController
  # re-finds the offending event from these two values so the form can link to it.
  #
  # Scoped to the catalogue on both sides, because the index it mirrors is partial (WHERE
  # online = 0) and a validation that outran its index would refuse rows the database accepts.
  # The rule is about the *public catalog* — two members must not catalogue one real event twice
  # — and it was never a claim about the world: online event names are arbitrary and repeat
  # weekly, so two different tournaments really do share a name and a date, and an online event
  # sharing one with a paper event is a coincidence rather than a duplicate. What keeps one online
  # event to one row is external_key, whose own partial UNIQUE index is the guarantee.
  def name_and_date_are_unique
    return if online?
    return if name_normalized.blank? || date.blank?

    clash = Tournament.catalogued.where(name_normalized: name_normalized, date: date)
    clash = clash.where.not(id: id) if persisted?
    errors.add(:name, "is already catalogued for this date") if clash.exists?
  end
end
