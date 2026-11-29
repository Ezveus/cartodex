require "test_helper"

class Tournaments::StandingsImportPlanTest < ActiveSupport::TestCase
  # tournaments(:one) is "Regional Championship" on 2026-03-14 with standings for Ash Ketchum
  # (masters, no field list) and Giovanni (masters, no field list).
  EXISTING = { event_name: "Regional Championship", event_date: Date.new(2026, 3, 14) }.freeze
  # What Admin::StandingsImportsController writes for /tournaments/577 — one event, one key.
  EVENT_KEY = "limitless-event:577".freeze

  test "groups rows into one event per name and date, newest first" do
    plan = plan_for([
      row(event_name: "World Championships 2026", event_date: Date.new(2026, 8, 28)),
      row(event_name: "NAIC 2026, New Orleans", event_date: Date.new(2026, 6, 10), player_name: "A"),
      row(event_name: "NAIC 2026, New Orleans", event_date: Date.new(2026, 6, 10), player_name: "B", division: "junior")
    ])

    assert_equal [ "World Championships 2026", "NAIC 2026, New Orleans" ], plan.events.map(&:name)
    # The Masters and Junior halves of one event are one EventPlan: they arrive as separate
    # Limitless headings and must not become separate rows of a public catalog.
    assert_equal 2, plan.events.second.rows.size
  end

  # tournaments.tier defaults to "regional" in the schema, so an undecided tier files a World
  # Championship as a Regional — which then reads a claimant's CP suggestion and structure from
  # the wrong tier (Tournament::CP_GRIDS), on a page only its creator or an admin can fix.
  test "derives the tier from the event name" do
    names = {
      "World Championships 2026" => "worlds",
      "NAIC 2026, New Orleans" => "international",
      "Regional Indianapolis, IN" => "regional",
      "Special Event Turin" => "regional",
      "Champions League Aichi" => "other"
    }

    names.each do |name, tier|
      event = plan_for([ row(event_name: name) ]).events.first
      assert_equal tier, event.tier, "#{name.inspect} should be #{tier}"
    end
  end

  # "standard-jp" is the Japanese card pool. Writing it as "standard" would force a western
  # StandardPool onto a Japanese event — the same lie a missing pool is refused for, in the other
  # direction — so it becomes `other` with a name, which needs no pool and is true.
  test "records a Japanese format as other rather than anchoring it to a western pool" do
    event = plan_for([ row(event_name: "Champions League Aichi", format: "standard-jp") ]).events.first

    assert_equal "other", event.format
    assert_equal "Standard (JP)", event.other_format_name
    assert_nil event.standard_pool
    assert_not event.blocked?
  end

  test "blocks a format cartodex has no value for" do
    event = plan_for([ row(format: "unlimited") ]).events.first

    assert event.blocked?
    assert_match(/unlimited/, event.blocked_reason)
    assert_equal [ :blocked ], event.rows.map(&:status).uniq
  end

  # Tournament requires a standard_pool when the format is standard, and StandardPool.at is nil
  # for any date before the earliest pool's legal_on. Inventing one, or quietly downgrading the
  # format, would both write a lie into a public catalog — so the event is refused with a reason
  # the admin can act on.
  test "blocks a Standard event no pool covers, and says which date" do
    event = plan_for([ row(event_date: Date.new(2024, 11, 2), event_name: "Regional Antwerp") ]).events.first

    assert event.blocked?
    assert_match(/2024-11-02/, event.blocked_reason)
  end

  test "reuses an existing event's own classification instead of re-deriving it" do
    event = plan_for([ row(**EXISTING) ]).events.first

    assert_equal tournaments(:one), event.tournament
    assert_equal tournaments(:one).tier, event.tier
    assert_equal standard_pools(:twm_por), event.standard_pool
    assert_empty event.similar_tournaments
  end

  # A hand-typed row naming an archetype and no list is the common case, and deck_id is NULL on
  # it. Filling that overwrites nothing — while skipping it would make the two runs an admin
  # actually makes (re-importing once Limitless posts the lists, enriching rows a member typed) do
  # nothing at all.
  test "enriches an existing standing that has no field list" do
    row_plan = plan_for([ row(**EXISTING, player_name: "Ash Ketchum") ]).events.first.rows.first

    assert_equal :enrich, row_plan.status
    assert_equal tournament_standings(:ash_masters), row_plan.standing
  end

  test "skips an existing standing when there is no list to add" do
    row_plan = plan_for([ row(**EXISTING, player_name: "Ash Ketchum", list_url: nil) ]).events.first.rows.first

    assert_equal :skip, row_plan.status
    assert_match(/no field list/, row_plan.reason)
  end

  # The UNIQUE key is (event, player, division), so a row a member typed under the form's Masters
  # default and the Senior row this import derives from a /SR suffix collide on nothing and both go
  # public — the same human, twice. Which of the two is right is a fact about a person, so the plan
  # flags it rather than resolving it.
  test "flags a player already recorded at the event in another division" do
    row_plan = plan_for([ row(**EXISTING, player_name: "Ash Ketchum", division: "senior") ]).events.first.rows.first

    assert_equal :create, row_plan.status
    assert_equal tournament_standings(:ash_masters), row_plan.other_division
  end

  test "blocks a row whose division suffix means nothing here" do
    row_plan = plan_for([ row(division: nil, division_suffix: "XX") ]).events.first.rows.first

    assert_equal :blocked, row_plan.status
    assert_match(/"XX"/, row_plan.reason)
  end

  # Per event *and* division: a cap applied across the whole event keeps ten Masters rows and drops
  # the single Junior one, which is the row hardest to find anywhere else.
  test "caps the best placements per division, not per event" do
    rows = [
      row(player_name: "M1", placement: 1), row(player_name: "M2", placement: 2),
      row(player_name: "M3", placement: 3),
      row(player_name: "J1", placement: 40, division: "junior")
    ]

    kept = plan_for(rows, limit_per_event: 2).events.first.rows.map { |r| r.row.player_name }

    assert_equal %w[M1 M2 J1], kept
  end

  test "keeps only the events whose name matches a filter" do
    rows = [ row(event_name: "World Championships 2026"), row(event_name: "Regional Indianapolis, IN") ]

    plan = plan_for(rows, event_filters: [ "world championships" ])

    assert_equal [ "World Championships 2026" ], plan.events.map(&:name)
  end

  test "reports a plan over the ceiling instead of importing it" do
    rows = [ row(player_name: "A"), row(player_name: "B") ]

    assert plan_for(rows, max_rows: 1).over_limit?
    assert_not plan_for(rows, max_rows: 2).over_limit?
  end

  # Limitless records the day an event starts, and a member cataloguing a three-day International
  # may well have typed the day they played, under a slightly different name. That duplicate is
  # invisible to the UNIQUE key on (name_normalized, date) and becomes undeletable the moment
  # anybody records a participation at it.
  test "warns about a near-identical event on a neighbouring date" do
    event = plan_for([ row(event_name: "Regional Championship 2026", event_date: Date.new(2026, 3, 15)) ]).events.first

    assert_nil event.tournament
    assert_equal [ tournaments(:one) ], event.similar_tournaments
  end

  # ---- the online source -------------------------------------------------------------------

  # TIER_PATTERNS reads an event *name*, and online event names are arbitrary — "TOURNAMENT OF
  # DOOM! WORLDS LCQ!", "CrownOfSpain #4". A name holding "Regional" would be filed as a Regional
  # and Tournament::CP_GRIDS would then be asked for championship points for an online event.
  test "forces an online event's tier instead of reading it out of the name" do
    name = "Regional Rumble Weekly #4"

    assert_equal "other", online_plan_for([ online_row(event_name: name) ]).events.first.tier
    # The same name on the paper source still reads as a Regional: the tier is forced, not removed.
    assert_equal "regional", plan_for([ row(event_name: name) ]).events.first.tier
  end

  # StandardPool.at reads legal_on — the date Play! Pokemon considers a pool legal, about two weeks
  # after the cards ship — while online play follows the release. Measured: 3 of 20 rows of one PBL
  # leaderboard predate that pool's legal_on, so anchoring by date files them under the previous
  # pool, in a sample whose other lists could not legally hold their cards.
  test "anchors an online event to the leaderboard's own pool, not to the pool its date was legal under" do
    date = Date.new(2026, 1, 20)
    # The premise of the test: on this date the two answers really do differ.
    assert_equal standard_pools(:twm_asc), StandardPool.at(date)

    event = online_plan_for([ online_row(event_date: date) ], standard_pool: standard_pools(:twm_por)).events.first

    assert_equal standard_pools(:twm_por), event.standard_pool
    assert_not event.blocked?
  end

  test "blocks an online Standard event with no pool, naming the set rather than the date" do
    event = online_plan_for([ online_row ], standard_pool: nil).events.first

    assert event.blocked?
    assert_match(/set/, event.blocked_reason)
    # Naming the date would send the admin looking for a pool that covers it, which is neither what
    # is missing nor anything an online run reads.
    assert_no_match(/\d{4}-\d{2}-\d{2}/, event.blocked_reason)
  end

  test "carries the online classification and the leaderboard's attendance onto the event" do
    event = online_plan_for([
      online_row(attendance: nil), online_row(player_name: "B", attendance: 197)
    ]).events.first

    assert event.online
    assert_equal({ "open" => 197 }, event.participant_counts)
    # The paper source publishes no attendance at all, which is why every event imported from it
    # has nil participant counts — and why the field is asked for rather than assumed.
    assert_not plan_for([ row ]).events.first.online
    assert_empty plan_for([ row ]).events.first.participant_counts
  end

  # Online event names are arbitrary and repeat weekly, so [name, date] — the paper source's
  # identity rule — merges two genuinely different tournaments into one. The merged event then
  # takes its attendance from whichever row came first, and the other event's row is refused for a
  # placement above a field size that was never its own.
  test "groups an online run by the event's own id, not by its name and date" do
    plan = online_plan_for([
      online_row(player_name: "Small", placement: 8, attendance: 10, event_key: "aaa"),
      online_row(player_name: "Large", placement: 150, attendance: 200, event_key: "bbb")
    ])

    assert_equal 2, plan.events.size
    assert_equal [ "aaa", "bbb" ], plan.events.map(&:external_key).sort
    assert_equal [ { "open" => 10 }, { "open" => 200 } ],
      plan.events.map(&:participant_counts).sort_by { |counts| counts.values.first }
  end

  # The other half: two rows of one event stay one event however its name is spelled, because the
  # id is what is asked, and a paper run keeps the pair it always used.
  test "groups an online run's rows by that id even when the names differ" do
    plan = online_plan_for([
      online_row(player_name: "A", event_name: "Pumpkaweekly #12"),
      online_row(player_name: "B", event_name: "Pumpkaweekly  #12 ")
    ])

    assert_equal 1, plan.events.size
    assert_equal 2, plan.events.sole.rows.size
    assert_nil plan_for([ row ]).events.first.external_key
  end

  # An online run re-reading its own leaderboard has to recognise the events it created last time,
  # which is the whole of the idempotence property — and by the id it wrote, never by a name two
  # weeklies share.
  test "finds an online event it created before by its external key" do
    existing = Tournament.create!(name: "Something else entirely", date: Date.new(2026, 2, 20),
      online: true, tier: "other", format: "standard", standard_pool: standard_pools(:twm_por),
      external_key: "aaa")

    event = online_plan_for([ online_row(event_key: "aaa") ]).events.sole

    assert_equal existing, event.tournament
  end

  # #similar_tournaments is an O(events x catalogued) Ruby scan, and this source writes twenty
  # events per archetype per pool — so an unscoped load lists online weeklies as "similar
  # tournaments" noise on every paper preview, over a set that grows without bound as it is used.
  test "never names an online event as a similar tournament" do
    Tournament.create!(name: "Regional Championship 2026 Weekly", date: Date.new(2026, 3, 15),
      online: true, tier: "other", format: "standard", standard_pool: standard_pools(:twm_por))

    event = plan_for([ row(event_name: "Regional Championship 2026", event_date: Date.new(2026, 3, 15)) ]).events.first

    assert_equal [ tournaments(:one) ], event.similar_tournaments
  end

  # ---- one whole event, every division ---------------------------------------------------------

  # This source publishes the *pool code* where the two older ones publish a format label, so its
  # rows say "TWM-POR" and the caller — which is the only thing that can resolve that string to a
  # StandardPool — states the pool. A run that states one is Standard by construction.
  test "classifies a whole-event run as Standard anchored to the pool its caller stated" do
    event = event_plan_for([ event_row ]).events.sole

    assert_equal "standard", event.format
    assert_equal standard_pools(:twm_por), event.standard_pool
    assert_equal EVENT_KEY, event.external_key
    assert_not event.blocked?
  end

  # The guard on #standard_pool_for moved off @online, which on its own leaves a whole-event run
  # with no pool falling straight through to StandardPool.at(date) — and on this date that answers
  # a pool, confidently and wrongly. The event page states its own card pool; a code that matches
  # nothing is a refusal, never a date lookup.
  test "refuses a whole-event run whose published pool code matched no pool" do
    date = Date.new(2026, 2, 20)
    # The premise: guessing from the date would have answered, which is what makes it dangerous.
    assert_equal standard_pools(:twm_por), StandardPool.at(date)

    event = event_plan_for([ event_row(event_date: date, format: "MEG-XYZ") ],
      standard_pool: nil).events.sole

    assert event.blocked?
    assert_nil event.standard_pool
    assert_match(/MEG-XYZ/, event.blocked_reason)
    assert_equal [ :blocked ], event.rows.map(&:status).uniq
  end

  # The three division pages of one event state three different field sizes — measured on 563,
  # Masters says 88 while Seniors and Juniors say "? Players" — and each one is the number
  # TournamentStanding#placement_within_division_field measures that division's placements against.
  test "reads one field size per division, not one for the event" do
    event = event_plan_for([
      event_row(division: "masters", attendance: 3122),
      event_row(division: "senior", division_suffix: "SR", attendance: 364, player_name: "S"),
      event_row(division: "junior", division_suffix: "JR", attendance: nil, player_name: "J")
    ]).events.sole

    assert_equal({ "masters" => 3122, "senior" => 364 }, event.participant_counts)
  end

  # A deck nobody has confirmed is a refusal that names the deck, never a guess: the same treatment
  # a row whose division cannot be read already gets, and the reason nothing wrong enters a public
  # wiki sheet silently.
  test "blocks a row whose Limitless deck nobody has mapped, naming the deck" do
    row_plan = event_plan_for([
      event_row(archetype_key: "284/9", archetype_label: "Dragapult Blaziken")
    ]).events.sole.rows.sole

    assert_equal :blocked, row_plan.status
    assert_match(/Dragapult Blaziken/, row_plan.reason)
    assert_nil row_plan.archetype
  end

  # The other half of the same rule, and the one that used to fall through. A deck cell Limitless
  # published in a shape LimitlessEventResults could not read yields no archetype_key at all, so a
  # guard written as "there is a key and nothing is mapped to it" never fires — and the row
  # previewed as an ordinary :create that then failed at import against the NOT NULL column.
  # Nothing wrong was written either way; what was wrong was the preview, which is the only thing
  # an admin reads before agreeing to publish 575 rows.
  test "blocks a row whose deck Limitless published in a shape the parser could not read" do
    row_plan = event_plan_for([ event_row(archetype_key: nil, archetype_label: nil) ])
      .events.sole.rows.sole

    assert_equal :blocked, row_plan.status
    assert_match(/no readable deck/, row_plan.reason)
    assert_nil row_plan.archetype
  end

  # The whole reason this source reads the pool off the page rather than off the date. The
  # hand-catalogue form pre-fills its anchor from StandardPool.at(date), which reads `legal_on` —
  # so a member who catalogues an event held in the fortnight after a set ships hands it the
  # previous pool, and an import that adopted that would file the whole field, and every field
  # list, in a bucket nobody played it in. Refused and named, never overruled.
  test "refuses an event whose catalogued pool disagrees with the one Limitless publishes" do
    tournament = Tournament.create!(
      name: "Regional Baltimore, MD", date: Date.new(2026, 2, 20), tier: "regional",
      format: "standard", standard_pool: standard_pools(:twm_asc)
    )
    event = event_plan_for([ event_row ], standard_pool: standard_pools(:twm_por)).events.sole

    assert event.blocked?
    assert_match(/#{standard_pools(:twm_por).name}/, event.blocked_reason)
    assert_match(/#{standard_pools(:twm_asc).name}/, event.blocked_reason)
    assert_equal tournament, event.tournament
    assert_equal [ :blocked ], event.rows.map(&:status).uniq
  end

  # The disagreement above can only be asked once both pools exist. A published pool cartodex has
  # never heard of, on an event a member catalogued by hand, used to reach it anyway — and it
  # answered "correct the event and re-run", which no edit of that event can satisfy while the pool
  # does not exist, while never naming the pool to create. The branch that knows what is missing
  # sits above it now.
  test "names the pool to create on a catalogued event whose published pool matches none" do
    Tournament.create!(
      name: "Regional Baltimore, MD", date: Date.new(2026, 2, 20), tier: "regional",
      format: "standard", standard_pool: standard_pools(:twm_asc)
    )
    event = event_plan_for([ event_row(format: "MEG-XYZ") ], standard_pool: nil).events.sole

    assert event.blocked?
    assert_match(/MEG-XYZ/, event.blocked_reason)
    assert_match(/Standard pools/, event.blocked_reason)
    assert_no_match(/correct the event/, event.blocked_reason)
    assert_equal [ :blocked ], event.rows.map(&:status).uniq
  end

  # And the ordinary case stays cheap: agreeing is not a disagreement, and an event a previous run
  # created must still be importable into on the next one.
  test "imports into a catalogued event whose pool is the one Limitless publishes" do
    Tournament.create!(
      name: "Regional Baltimore, MD", date: Date.new(2026, 2, 20), tier: "regional",
      format: "standard", standard_pool: standard_pools(:twm_por)
    )
    event = event_plan_for([ event_row ], standard_pool: standard_pools(:twm_por)).events.sole

    assert_not event.blocked?
    assert_nil event.blocked_reason
    assert_equal [ :create ], event.rows.map(&:status)
  end

  # The confirmed answer travels on the row, because an event's sheet holds 45 distinct decks over
  # 575 rows and there is no single archetype for the run to carry.
  test "carries the confirmed archetype of each row's own deck" do
    rows = event_plan_for([
      event_row(archetype_key: "284", archetype_label: "Dragapult", placement: 1),
      event_row(archetype_key: "284/3", archetype_label: "Dragapult Dusknoir",
        player_name: "Andrew Hedrick", placement: 2)
    ]).events.sole.rows

    assert_equal [ archetypes(:ogerpon), archetypes(:budew_ogerpon) ], rows.map(&:archetype)
    assert_equal [ :create, :create ], rows.map(&:status)
  end

  # The first run of an event somebody catalogued by hand has to find their row: it carries no key
  # at all, so the key alone would plan a create that the (name, date) UNIQUE index then refuses.
  test "falls back to the event's name and date when nothing carries the key yet" do
    event = event_plan_for([
      event_row(event_name: "Regional Championship", event_date: Date.new(2026, 3, 14))
    ]).events.sole

    assert_equal tournaments(:one), event.tournament
  end

  # And once a run has written that key, it is what finds the event again — a member renaming it in
  # the meantime is an ordinary thing on a wiki-governed catalog, and the name lookup would then
  # plan a second row for the same real event.
  test "finds a renamed event by the key a run wrote onto it" do
    tournaments(:one).update!(external_key: EVENT_KEY, name: "Regional Baltimore (renamed)")

    event = event_plan_for([
      event_row(event_name: "Regional Championship", event_date: Date.new(2026, 3, 14))
    ]).events.sole

    assert_equal tournaments(:one), event.tournament
  end

  private

  def row(**overrides)
    Tournaments::LimitlessResults::Row.new(
      **{
        event_name: "World Championships 2026", event_date: Date.new(2026, 8, 28),
        division: "masters", division_suffix: nil, format: "standard",
        player_name: "Tomi Markkula", placement: 4,
        list_url: "https://limitlesstcg.com/decks/list/28788"
      }.merge(overrides)
    )
  end

  def plan_for(rows, **options)
    Tournaments::StandingsImportPlan.call(rows: rows, **options)
  end

  # The online source's own Row: the same eight fields the plan reads, plus the five
  # Tournaments::OnlineResults adds — the slug that is the player's real identity, the attendance,
  # the record, and the tournament id that breaks a tie between two events on one date.
  def online_row(**overrides)
    Tournaments::OnlineResults::Row.new(
      **{
        event_name: "Pumpkaweekly #12", event_date: Date.new(2026, 2, 20),
        division: "open", division_suffix: nil, format: "standard",
        player_name: "JRobrueda", placement: 2,
        list_url: "https://play.limitlesstcg.com/tournament/aaa/player/jrobrueda/decklist",
        player_slug: "jrobrueda", attendance: 197, wins: 8, losses: 0, ties: 0, event_key: "aaa"
      }.merge(overrides)
    )
  end

  def online_plan_for(rows, standard_pool: standard_pools(:twm_por), **options)
    Tournaments::StandingsImportPlan.call(rows: rows, online: true, standard_pool: standard_pool, **options)
  end

  # The third source's own Row: the same eight fields the plan reads, plus the deck reference that
  # decides the archetype per row, its label, and the division's own field size. `format` is the
  # pool code as published — "TWM-POR", StandardPool#name byte for byte — and not a format label,
  # and `list_url` is the synthetic key Tournaments::EventDecklists answers on.
  def event_row(**overrides)
    Tournaments::LimitlessEventResults::Row.new(
      **{
        event_name: "Regional Baltimore, MD", event_date: Date.new(2026, 2, 20),
        division: "masters", division_suffix: nil, format: "TWM-POR",
        player_name: "Dylan Kasturi", placement: 1, list_url: "577/masters/1",
        archetype_key: "284", archetype_label: "Dragapult", attendance: 3122
      }.merge(overrides)
    )
  end

  # A whole event is one event, and the caller states both the things its rows cannot: the source's
  # own id for it, and the StandardPool its published pool code resolved to.
  def event_plan_for(rows, standard_pool: standard_pools(:twm_por), **options)
    Tournaments::StandingsImportPlan.call(rows: rows, event_key: EVENT_KEY,
      standard_pool: standard_pool, **options)
  end
end
