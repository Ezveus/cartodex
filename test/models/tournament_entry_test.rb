require "test_helper"

class TournamentEntryTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @deck = decks(:one)
    @tournament = tournaments(:two) # user one has no entry here, so a fresh one is valid
  end

  test "requires a tournament, a user and a deck" do
    entry = TournamentEntry.new

    assert_not entry.valid?
    assert_includes entry.errors[:tournament], "must exist"
    assert_includes entry.errors[:user], "must exist"
    assert_includes entry.errors[:deck], "must exist"
  end

  test "rejects a placement greater than the participant count" do
    entry = build_entry(participant_count: 8, placement: 9)

    assert_not entry.valid?
    assert_includes entry.errors[:placement], "can't be greater than the number of participants"
  end

  test "rejects a deck belonging to another user" do
    entry = build_entry(deck: decks(:two))

    assert_not entry.valid?
    assert_includes entry.errors[:deck], "must belong to the same user"
  end

  test "rejects a tournament profile belonging to another user" do
    entry = build_entry(tournament_profile: tournament_profiles(:giovanni))

    assert_not entry.valid?
    assert_includes entry.errors[:tournament_profile], "must belong to the same user"
  end

  test "rejects a negative championship point total" do
    entry = build_entry(championship_points: -1)

    assert_not entry.valid?
    assert_includes entry.errors[:championship_points], "must be greater than or equal to 0"
  end

  # First branch of one_entry_per_player: the same profile twice in one event.
  test "refuses a second entry for the same tournament profile" do
    existing = tournament_entries(:one)
    duplicate = TournamentEntry.new(
      user: existing.user, tournament: existing.tournament,
      deck: existing.deck, deck_version: existing.deck_version, tournament_profile: existing.tournament_profile
    )

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:tournament], "already has a participation for this player"
  end

  # Second branch: no profile at all. This is the one a single unique index would have missed,
  # because SQLite treats NULLs as distinct.
  test "refuses a second profile-less entry for the same user and tournament" do
    existing = tournament_entries(:shared_event)
    assert_nil existing.tournament_profile_id, "sanity: this fixture is the profile-less case"

    duplicate = TournamentEntry.new(
      user: existing.user, tournament: existing.tournament, deck: existing.deck,
      deck_version: existing.deck_version
    )

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:tournament], "already has a participation for this player"
  end

  # The `user_id` half of the profile-less branch, which the refusal test above cannot pin:
  # `where(tournament_profile_id: nil)` renders as IS NULL, so the profile branch answers
  # correctly for a nil profile too, and a branch that dropped user_id would still refuse the
  # duplicate. What only the right branch allows is a *second member* with no profile.
  test "another member may record a profile-less entry on the same tournament" do
    existing = tournament_entries(:shared_event)
    assert_nil existing.tournament_profile_id, "sanity: this fixture is the profile-less case"

    other = TournamentEntry.new(
      user: users(:one), tournament: existing.tournament, deck: decks(:one),
      deck_version: deck_versions(:one)
    )

    assert other.valid?, other.errors.full_messages.to_sentence
  end

  test "allows one entry per profile the user manages" do
    existing = tournament_entries(:one)
    second = TournamentEntry.new(
      user: existing.user, tournament: existing.tournament,
      deck: existing.deck, deck_version: existing.deck_version, tournament_profile: tournament_profiles(:misty)
    )

    assert second.valid?, second.errors.full_messages.to_sentence
  end

  test "two members may both have an entry in one tournament" do
    assert_equal 2, tournaments(:one).entries.count
    assert_equal 2, tournaments(:one).entries.map(&:user_id).uniq.size
  end

  test "an entry does not collide with itself when re-saved" do
    assert tournament_entries(:one).valid?
  end

  # DeckResult#entry_belongs_to_same_deck is the other half of this rule, and it is checked when
  # the *result* is saved — nothing re-checks it when the entry moves underneath. Left alone,
  # the update succeeds and every attached result silently becomes invalid.
  test "refuses to change deck while matches are attached to the entry" do
    entry = tournament_entries(:one)
    entry.deck.deck_results.create!(result: "win", played_at: Time.current, tournament_entry: entry, round: 1)
    other_deck = Deck.create!(user: users(:one), name: "Other Deck", standard_pool: standard_pools(:twm_por))

    assert_not entry.update(deck: other_deck, deck_version: deck_version_for(other_deck))
    assert_includes entry.errors[:deck], "can't be changed while matches are attached to this participation"
    assert_equal decks(:one).id, entry.reload.deck_id
  end

  test "the deck may be changed once no match is attached" do
    entry = tournament_entries(:one)
    assert_empty entry.deck_results, "sanity: the fixture entry has no attached match"

    other_deck = Deck.create!(user: users(:one), name: "Other Deck", standard_pool: standard_pools(:twm_por))

    assert entry.update(deck: other_deck, deck_version: deck_version_for(other_deck)), entry.errors.full_messages.to_sentence
  end

  # --- The resolved field and what reads it (#272) ---------------------------------------------

  test "suggested_championship_points reads the event's (season, tier) grid with its own placement" do
    entry = build_entry(placement: 1, tournament: stuttgart)

    assert_equal 15, entry.suggested_championship_points
  end

  test "suggested_championship_points is nil without a placement" do
    assert_nil build_entry(placement: nil, tournament: stuttgart).suggested_championship_points
  end

  test "suggested_championship_points is nil at an event of a season with no sourced table" do
    entry = build_entry(placement: 1, participant_count: 12)
    entry.tournament = tournaments(:two) # League Cup, 2026-02-01: the 2026 season, sourced (#273)
    assert_equal 50, entry.suggested_championship_points

    entry.tournament.date = Date.new(2025, 2, 1) # the 2025 season: nothing sourced
    assert_nil entry.suggested_championship_points
  end

  test "the field is the event's column for the profile's division, ahead of the stored count" do
    entry = build_entry(tournament: stuttgart, tournament_profile: masters_profile, participant_count: 135)

    assert_equal Tournament::DivisionField.new(count: 121, division: "masters"), entry.division_field
    assert_equal 121, entry.field_size
  end

  # ash is born 2014: Junior during the 2026 season, Senior today and from then on. Reading the
  # division with today's date would pick the Senior column for an event of last season.
  test "the division is read on the event's date, not today's" do
    event = tournaments(:one) # 2026-03-14
    event.assign_attributes(junior_participant_count: 6, senior_participant_count: 8, masters_participant_count: 121)
    entry = build_entry(tournament: event, tournament_profile: tournament_profiles(:ash), participant_count: 512)

    assert_equal "senior", tournament_profiles(:ash).division.to_s, "sanity: Senior today"
    assert_equal Tournament::DivisionField.new(count: 6, division: "junior"), entry.division_field
  end

  test "the stored count is the fallback when the event lacks the division's size" do
    event = stuttgart
    event.masters_participant_count = nil
    entry = build_entry(tournament: event, tournament_profile: masters_profile, participant_count: 135)

    assert_equal Tournament::DivisionField.new(count: 135, division: nil), entry.division_field
  end

  test "the stored count is the fallback for an entry with no profile" do
    entry = build_entry(tournament: stuttgart, participant_count: 40)

    assert_equal 40, entry.field_size
    assert_not entry.division_field.from_event?
  end

  # date_of_birth is validated present, so only a callback-skipping write produces this; the
  # profile then has no division and the event cannot answer.
  test "the stored count is the fallback for a profile with no date of birth" do
    profile = masters_profile
    profile.date_of_birth = nil
    entry = build_entry(tournament: stuttgart, tournament_profile: profile, participant_count: 40)

    assert_equal 40, entry.field_size
  end

  test "the field is nil when neither the event nor the entry knows it" do
    assert_nil build_entry(tournament: stuttgart, participant_count: nil).division_field
  end

  test "Stuttgart with a stored 135 validates a Masters placement against 121" do
    entry = build_entry(tournament: stuttgart, tournament_profile: masters_profile, participant_count: 135, placement: 122)

    assert_not entry.valid?
    assert_includes entry.errors[:placement], "can't be greater than the Masters field size recorded on the event (121)"
    entry.placement = 121
    entry.valid?
    assert_empty entry.errors[:placement]
  end

  # The stored number is not read at all while the event answers — not as a second cap either.
  test "a placement above a stale stored count is valid when the event's field allows it" do
    entry = build_entry(tournament: stuttgart, tournament_profile: masters_profile, participant_count: 8, placement: 50)

    entry.valid?
    assert_empty entry.errors[:placement]
  end

  # A League Cup's 33–64 band has kicker 128: 121 misses it, a stored 135 would meet it.
  test "the suggestion reads the resolved field, not the stored count" do
    cup = stuttgart
    cup.tier = "league_cup"
    entry = build_entry(tournament: cup, tournament_profile: masters_profile, participant_count: 135, placement: 33)

    assert_equal 0, entry.suggested_championship_points
  end

  test "changing the event's division size changes the suggestion" do
    entry = build_entry(tournament: stuttgart, tournament_profile: masters_profile, placement: 17)
    assert_equal 4, entry.suggested_championship_points

    entry.tournament.masters_participant_count = 47
    assert_equal 0, entry.suggested_championship_points
  end

  test "standard_top_cut reads the resolved field" do
    cup = stuttgart
    cup.tier = "league_cup"
    cup.masters_participant_count = 16

    assert_equal 4, build_entry(tournament: cup, tournament_profile: masters_profile, participant_count: 70).standard_top_cut,
      "the event's 16 Masters cut to 4; the stored 70 would cut to 8"
  end

  test "a 2026-season Regional entry suggests that season's points" do
    regional = stuttgart
    regional.tier = "regional"
    regional.date = Date.new(2026, 3, 14)
    regional.masters_participant_count = 1100

    assert_equal 40, build_entry(tournament: regional, tournament_profile: masters_profile, placement: 300).suggested_championship_points
  end

  # tournaments(:two) is a 2026-season League Cup: the handbook cuts it to 4 up to 20 players and to
  # 8 beyond, never to the Top 16 the old bands printed for 65-226.
  test "standard_top_cut bands the fallback count at a tier that has a cut" do
    assert_nil build_entry(participant_count: 8).standard_top_cut
    assert_equal 4, build_entry(participant_count: 16).standard_top_cut
    assert_equal 8, build_entry(participant_count: 226).standard_top_cut
    assert_nil build_entry(participant_count: nil).standard_top_cut
  end

  test "a League Challenge entry never has a top cut" do
    assert_nil build_entry(tournament: stuttgart, participant_count: 2000).standard_top_cut
  end

  test "swiss_rounds and paid_depth read the resolved field" do
    entry = build_entry(tournament: stuttgart, tournament_profile: masters_profile, participant_count: 300)

    assert_equal 7, entry.swiss_rounds
    assert_equal 32, entry.paid_depth
  end

  test "destroying an entry leaves its matches and its event alone" do
    entry = tournament_entries(:one)
    result = entry.deck.deck_results.create!(result: "win", played_at: Time.current, tournament_entry: entry, round: 1)

    assert_no_difference -> { Tournament.count } do
      assert_difference -> { DeckResult.count }, 0 do
        entry.destroy
      end
    end

    assert_nil result.reload.tournament_entry_id
  end

  # A bye exists only inside its participation, so it goes with it; every other result stays on
  # the deck as a plain result, its round cleared with the participation (the CHECK
  # deck_results_round_within_participation refuses a round left behind).
  test "destroying an entry deletes its byes and detaches its other results without a round" do
    entry = tournament_entries(:one)
    losses = (1..3).map do |round|
      entry.deck.deck_results.create!(result: "loss", played_at: Time.current, tournament_entry: entry, round: round)
    end
    bye = entry.deck.deck_results.create!(result: "bye", played_at: Time.current, tournament_entry: entry, round: 4)

    assert_difference -> { DeckResult.count }, -1 do
      assert entry.destroy, entry.errors.full_messages.to_sentence
    end

    assert_not DeckResult.exists?(bye.id)
    losses.each(&:reload)
    assert_equal [ nil ], losses.map(&:tournament_entry_id).uniq
    assert_equal [ nil ], losses.map(&:round).uniq
  end

  # Already true before this feature, and worth pinning now that a deck can have no owner:
  # deck_belongs_to_user compares deck.user_id != user_id, so a field list can never be used as
  # a member's own participation deck. The guard was there for free — this is the test that says
  # somebody checked.
  test "a tournament field list cannot be used as a participation deck" do
    entry = tournament_entries(:one)

    refute entry.update(deck: decks(:field_list))
    assert_includes entry.errors[:deck], "must belong to the same user"
  end

  # :nullify, not :destroy — the opposite call from Tournament#standings, and the whole reason
  # the two tables are separate: deleting my private participation must not erase a public row
  # other members read.
  test "deleting a participation unlinks its standing rather than deleting it" do
    entry = tournament_entries(:one)
    standing = tournament_standings(:ash_masters)
    standing.update!(tournament_entry: entry)

    assert_no_difference -> { TournamentStanding.count } do
      entry.destroy
    end
    assert_nil standing.reload.tournament_entry_id
  end

  test "an entry without a version is invalid" do
    entry = build_entry(deck_version: nil)

    assert_not entry.valid?
    assert_includes entry.errors[:deck_version], "must exist"
  end

  test "an entry may not hang off another deck's version" do
    entry = build_entry(deck_version: deck_versions(:two))

    assert_not entry.valid?
    assert_includes entry.errors[:deck_version], "must belong to the same deck"
  end

  # Results inherit their participation's version, so moving the participation moves them.
  test "moving an entry to another version moves its results with it" do
    entry = tournament_entries(:one)
    results = 2.times.map { |i| entry.deck.deck_results.create!(result: "win", tournament_entry: entry, round: i + 1) }
    v2 = Decks::VersionSnapshot.call(entry.deck)

    assert entry.update(deck_version: v2), entry.errors.full_messages.to_sentence

    assert_equal [ v2.id ] * 2, results.map { |result| result.reload.deck_version_id }
  end

  test "an invalid entry update leaves its results on their version" do
    entry = tournament_entries(:one)
    result = entry.deck.deck_results.create!(result: "win", tournament_entry: entry, round: 1)
    v2 = Decks::VersionSnapshot.call(entry.deck)

    assert_not entry.update(deck_version: v2, placement: 600)

    assert_equal deck_versions(:one), result.reload.deck_version
    assert_equal deck_versions(:one), entry.reload.deck_version
  end

  private

  # Régio Stuttgart - Challenge 2, the event that motivated #272. Unsaved: the readers under
  # test take the event as it is in memory.
  def stuttgart
    Tournament.new(name: "Régio Stuttgart - Challenge 2", date: Date.new(2026, 11, 29), tier: "league_challenge",
                   format: "expanded", junior_participant_count: 6, senior_participant_count: 8,
                   masters_participant_count: 121)
  end

  def masters_profile
    TournamentProfile.new(user: @user, player_name: "Adult", player_id: "9000001", date_of_birth: Date.new(1992, 5, 1))
  end

  def build_entry(attrs = {})
    TournamentEntry.new({ user: @user, tournament: @tournament, deck: @deck, deck_version: deck_versions(:one) }.merge(attrs))
  end
end
