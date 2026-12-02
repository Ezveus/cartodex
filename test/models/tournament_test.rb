require "test_helper"

class TournamentTest < ActiveSupport::TestCase
  test "requires name and date" do
    tournament = Tournament.new
    assert_not tournament.valid?
    assert_includes tournament.errors[:name], "can't be blank"
    assert_includes tournament.errors[:date], "can't be blank"
  end

  test "requires other_format_name when format is other" do
    tournament = build_tournament(format: "other")
    assert_not tournament.valid?
    assert_includes tournament.errors[:other_format_name], "can't be blank"
  end

  test "clears other_format_name when format is not other" do
    tournament = build_tournament(format: "standard", standard_pool: standard_pools(:twm_por), other_format_name: "Pocket")
    tournament.valid?
    assert_nil tournament.other_format_name
  end

  test "requires a standard pool when the format is standard" do
    tournament = build_tournament(format: "standard", standard_pool: nil)

    assert_not tournament.valid?
    assert_includes tournament.errors[:standard_pool], "can't be blank"
  end

  test "clears the standard pool when the format is not standard" do
    tournament = build_tournament(format: "expanded", standard_pool: standard_pools(:twm_por))

    tournament.validate

    assert_nil tournament.standard_pool_id
  end

  # Distinct from the clearing test above: that one only checks the field gets nilled out, not
  # that the record ends up valid. An unconditional presence validation would clear the field and
  # still fail — this is what actually proves the "if: :standard?" guard is doing its job.
  test "does not require a standard pool when the format is not standard" do
    assert build_tournament(format: "expanded", standard_pool: nil).valid?
  end

  test "format_label names the standard pool the tournament was played under" do
    tournament = build_tournament(format: "standard", standard_pool: standard_pools(:twm_por))

    assert_equal "Standard (TWM-POR)", tournament.format_label
  end

  test "refuses a second event with the same name on the same date" do
    duplicate = build_tournament(name: tournaments(:one).name, date: tournaments(:one).date)

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:name], "is already catalogued for this date"
  end

  # The whole reason name_normalized exists: SQLite's LIKE and lower() fold ASCII A-Z only, so
  # a uniqueness check written against `name` would let this row through.
  test "the duplicate check folds case and accents" do
    tournaments(:one).update!(name: "Régionale de Lyon")

    duplicate = build_tournament(name: "RÉGIONALE DE LYON", date: tournaments(:one).date)

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:name], "is already catalogued for this date"
  end

  # (name_normalized, date) is the only thing between the catalog and two rows for one real
  # event, and a name arrives copy-pasted — with a trailing space, or a double space where a
  # line wrapped — far more often than it arrives typed.
  test "the duplicate check ignores surrounding and repeated whitespace" do
    duplicate = build_tournament(name: "  Regional   Championship ", date: tournaments(:one).date)

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:name], "is already catalogued for this date"
  end

  # (name_normalized, date) UNIQUE is a rule about the *public catalog* — two members must not
  # catalogue one real event twice — and it was never a claim about the world. Online event names
  # are arbitrary and repeat weekly, so the index is partial (WHERE online = 0) and the validation
  # is scoped to match it: a paper Regional and an online weekly may share a name and a date, and
  # neither is a duplicate of the other.
  test "an online event may share a name and a date with a catalogued one" do
    online = build_tournament(name: tournaments(:one).name, date: tournaments(:one).date, online: true)

    assert online.valid?
    assert_nothing_raised { online.save! }
  end

  test "two online events may share a name and a date" do
    date = Date.current
    Tournament.create!(name: "Pumpkaweekly #12", date: date, tier: "other", format: "expanded",
      online: true, external_key: "aaa")

    assert build_tournament(name: "Pumpkaweekly #12", date: date, online: true,
      external_key: "bbb").valid?
  end

  # What keeps one online event to one row instead. Partial, because SQLite treats NULLs as
  # distinct: over the whole column every paper event would collide with every other.
  test "two events may not share an external key" do
    date = Date.current
    Tournament.create!(name: "Pumpkaweekly #12", date: date, tier: "other", format: "expanded",
      online: true, external_key: "aaa")

    assert_raises ActiveRecord::RecordNotUnique do
      Tournament.create!(name: "Pumpkaweekly #13", date: date + 1, tier: "other", format: "expanded",
        online: true, external_key: "aaa")
    end
  end

  # The index behind the validation two tests above, and the reason to reach past the validation
  # to reach it: making that rule partial is exactly the edit that could have made it vacuous, and
  # a validation-only test would still pass with no index at all.
  test "the catalogue still refuses two rows for one paper event at the database" do
    duplicate = build_tournament(name: tournaments(:one).name, date: tournaments(:one).date)

    assert_raises ActiveRecord::RecordNotUnique do
      duplicate.save!(validate: false)
    end
  end

  test "the same name on another date is a different event" do
    assert build_tournament(name: tournaments(:one).name, date: tournaments(:one).date + 1).valid?
  end

  test "an event keeps its own name when re-saved" do
    assert tournaments(:one).valid?, "a persisted event must not collide with itself"
  end

  test "refuses to be destroyed while a participation points at it" do
    tournament = tournaments(:one)
    assert_predicate tournament.entries, :any?, "sanity: the fixture has participations"

    assert_no_difference -> { Tournament.count } do
      assert_not tournament.destroy
    end
  end

  test "is destroyed once nothing points at it" do
    tournament = tournaments(:one)
    tournament.entries.destroy_all

    assert_difference -> { Tournament.count }, -1 do
      assert tournament.destroy
    end
  end

  # Uppercase accented letter in the stored name on purpose — see the note in DeckTest: only
  # name_normalized can match a lowercase query against it.
  test "name_matching ignores case on accented letters" do
    tournament = tournaments(:one)
    tournament.update!(name: "RÉGIONALE de Lyon")

    %w[RÉGIONALE Régionale régionale].each do |query|
      assert_includes Tournament.name_matching(query), tournament, "#{query.inspect} must match"
    end
  end

  # The stored side and the query side share one normalization or they share none: squishing
  # only what is saved would make a name typed with a double space unfindable.
  test "name_matching squishes the query as well as the stored name" do
    tournament = tournaments(:one)
    tournament.update!(name: "Regional  Championship")

    [ "regional championship", "  regional   championship " ].each do |query|
      assert_includes Tournament.name_matching(query), tournament, "#{query.inspect} must match"
    end
  end

  test "name_matching treats LIKE metacharacters in the query as literals" do
    assert_includes Tournament.name_matching("regional"), tournaments(:one), "sanity: the plain spelling matches"
    assert_empty Tournament.name_matching("reg_onal"), "_ must not act as a wildcard"
    assert_empty Tournament.name_matching("regi%nal"), "% must not act as a wildcard"
  end

  test "every tournament fixture carries the normalization its name implies" do
    Tournament.find_each do |tournament|
      assert_equal tournament.name.squish.downcase, tournament.name_normalized,
        "#{tournament.name.inspect} fixture is out of step"
    end
  end

  test "participant_count_for reads the column for the division it is handed" do
    tournament = tournaments(:one)
    tournament.update!(junior_participant_count: 12, senior_participant_count: 30,
                       masters_participant_count: 512)

    assert_equal 12, tournament.participant_count_for("junior")
    assert_equal 30, tournament.participant_count_for(:senior)
    assert_equal 512, tournament.participant_count_for("masters")
    assert_nil tournament.participant_count_for("mystery")
  end

  test "a field size must be a positive integer when given" do
    tournament = tournaments(:one)

    refute tournament.update(masters_participant_count: 0)
    assert_includes tournament.errors.attribute_names, :masters_participant_count
    assert tournament.update(masters_participant_count: nil)
  end

  # :destroy, unlike :entries' restrict_with_error: a standing is a line of the event's own
  # public sheet, not somebody's private record of having been there.
  test "deleting an event takes its standings with it" do
    tournament = tournaments(:one)
    tournament.entries.destroy_all

    assert_difference -> { TournamentStanding.count }, -tournament.standings.count do
      assert tournament.destroy
    end
  end

  test "an event still refuses to be deleted while a participation survives" do
    tournament = tournaments(:one)

    assert_no_difference -> { TournamentStanding.count } do
      refute tournament.destroy
    end
  end

  # --- Championship Points (#272) -------------------------------------------------------------

  test "the 2027 League Challenge pays 15 for a win, whatever the field" do
    challenge = build_tournament(tier: "league_challenge", date: Date.new(2026, 11, 29))

    assert_equal 15, challenge.championship_points_for(1, 6)
    assert_equal 15, challenge.championship_points_for(1, nil), "1st place's kicker is 0: met by any field"
  end

  test "the 2027 League Cup pays 50 for a win without a field" do
    assert_equal 50, build_tournament(tier: "league_cup", date: Date.new(2026, 11, 29)).championship_points_for(1, nil)
  end

  test "a band whose kicker exceeds the division field pays 0, not the band's points" do
    challenge = build_tournament(tier: "league_challenge", date: Date.new(2026, 11, 29))

    assert_equal 0, challenge.championship_points_for(3, 6), "Junior field 6, 3rd: kicker 8 not met"
    assert_equal 10, challenge.championship_points_for(4, 8), "Senior field 8, 4th: kicker 8 met"
    assert_equal 0, challenge.championship_points_for(5, 8), "Senior field 8, 5th: kicker 14 not met"
    assert_equal 4, challenge.championship_points_for(32, 121), "Masters field 121, 32nd"
    assert_equal 0, challenge.championship_points_for(33, 121), "Masters field 121, 33rd: below the last band"
  end

  # The kicker is "at least": a field exactly at it pays, one player short does not. Both cups'
  # 17–32 band, where a wrong comparison would most plausibly hide.
  test "a kicker is met by a field equal to it and missed one player short" do
    cup = build_tournament(tier: "league_cup", date: Date.new(2026, 11, 29))

    assert_equal 16, cup.championship_points_for(20, 80)
    assert_equal 0, cup.championship_points_for(20, 79)
    assert_equal 13, cup.championship_points_for(64, 128)
    assert_equal 0, cup.championship_points_for(65, 300), "below the cup's last band"
  end

  test "without a field, only a kicker the placement itself proves is decidable" do
    challenge = build_tournament(tier: "league_challenge", date: Date.new(2026, 11, 29))

    assert_nil challenge.championship_points_for(2, nil), "2nd proves a field of 2, kicker is 4"
    assert_nil challenge.championship_points_for(17, nil)
    assert_equal 0, challenge.championship_points_for(33, nil), "no field makes 33rd pay"
    assert_nil challenge.championship_points_for(nil, 121)
  end

  test "no sourced grid, no suggestion" do
    [ Date.new(2025, 11, 29), Date.new(2026, 11, 29) ].each do |date|
      %w[worlds other].each do |tier|
        assert_nil build_tournament(tier: tier, date: date).championship_points_for(1, 500), "#{tier} #{date}"
        assert_nil build_tournament(tier: tier, date: date).paid_depth_for(500), "#{tier} #{date}"
      end
    end
    %w[league_challenge league_cup regional international].each do |tier|
      assert_nil build_tournament(tier: tier, date: Date.new(2025, 8, 31)).championship_points_for(1, 50),
        "#{tier}: the 2025 season has no sourced table"
    end
    assert_equal 15, build_tournament(tier: "league_challenge", date: Date.new(2025, 9, 1)).championship_points_for(1, 50),
      "the 2026 season starts on 2025-09-01"
  end

  test "the paid depth is the end of the deepest band whose kicker the field meets" do
    challenge = build_tournament(tier: "league_challenge", date: Date.new(2026, 11, 29))

    assert_equal 2, challenge.paid_depth_for(6)
    assert_equal 4, challenge.paid_depth_for(8)
    assert_equal 32, challenge.paid_depth_for(121)
    assert_equal 1, challenge.paid_depth_for(3)
    assert_nil challenge.paid_depth_for(nil)
    assert_equal 32, build_tournament(tier: "league_cup", date: Date.new(2026, 11, 29)).paid_depth_for(121)
  end

  test "Swiss rounds follow the official table at the two league tiers only" do
    challenge = build_tournament(tier: "league_challenge", date: Date.new(2026, 11, 29))

    assert_nil challenge.swiss_rounds_for(3)
    assert_equal 3, challenge.swiss_rounds_for(4)
    assert_equal 3, challenge.swiss_rounds_for(8)
    assert_equal 4, challenge.swiss_rounds_for(9)
    assert_equal 7, challenge.swiss_rounds_for(121)
    assert_equal 8, challenge.swiss_rounds_for(226)
    assert_equal 8, challenge.swiss_rounds_for(227), "the handbook goes on past 226"
    assert_equal 10, challenge.swiss_rounds_for(5000)
    assert_nil challenge.swiss_rounds_for(nil)
    assert_equal 7, build_tournament(tier: "league_cup").swiss_rounds_for(121)
    assert_nil build_tournament(tier: "regional").swiss_rounds_for(121)
  end

  test "a League Challenge never has a top cut, at any field" do
    challenge = build_tournament(tier: "league_challenge", date: Date.new(2026, 11, 29))

    [ 1, 8, 121, 2000 ].each do |field|
      assert_nil challenge.top_cut_for(field), "field #{field}"
      assert challenge.top_cut_known?(field), "field #{field}: no cut is a sourced answer"
    end
    refute challenge.top_cut_known?(nil)
  end

  # Variant #3: 0 single-elimination rounds up to 8 players, 2 (a top 4) up to 20, 3 (a top 8)
  # beyond — every boundary, both sides.
  test "a League Cup cuts to the handbook's single-day structure" do
    cup = build_tournament(tier: "league_cup", date: Date.new(2026, 11, 29))

    { 4 => nil, 8 => nil, 9 => 4, 20 => 4, 21 => 8, 121 => 8, 5000 => 8 }.each do |field, cut|
      assert_equal_or_nil cut, cup.top_cut_for(field), "field #{field}"
      assert cup.top_cut_known?(field), "field #{field}"
    end
    assert_nil cup.top_cut_for(3)
    refute cup.top_cut_known?(3), "the handbook's tables start at 4 players"
    refute_predicate cup, :asymmetrical_top_cut?
  end

  test "a Regional and an International cut asymmetrically to at most 8 nominal" do
    %w[regional international].each do |tier|
      event = build_tournament(tier: tier, date: Date.new(2026, 11, 29))

      { 4 => nil, 8 => nil, 9 => 2, 16 => 2, 17 => 4, 32 => 4, 33 => 6, 64 => 6, 65 => 8, 700 => 8,
        8192 => 8 }.each do |field, cut|
        assert_equal_or_nil cut, event.top_cut_for(field), "#{tier} field #{field}"
        assert event.top_cut_known?(field), "#{tier} field #{field}"
      end
      refute event.top_cut_known?(8193), "#{tier}: beyond the handbook's last row"
      assert_predicate event, :asymmetrical_top_cut?
    end
  end

  test "no sourced structure outside the 2026 and 2027 seasons, nor at Worlds or other" do
    %w[league_challenge league_cup regional international].each do |tier|
      assert build_tournament(tier: tier, date: Date.new(2025, 9, 1)).top_cut_known?(100), "#{tier} 2026 season"
      assert build_tournament(tier: tier, date: Date.new(2027, 8, 31)).top_cut_known?(100), "#{tier} 2027 season"
      refute build_tournament(tier: tier, date: Date.new(2025, 8, 31)).top_cut_known?(100), "#{tier} 2025 season"
      refute build_tournament(tier: tier, date: Date.new(2027, 9, 1)).top_cut_known?(100), "#{tier} 2028 season"
      assert_nil build_tournament(tier: tier, date: Date.new(2025, 8, 31)).top_cut_for(100), tier
    end
    %w[worlds other].each do |tier|
      event = build_tournament(tier: tier, date: Date.new(2026, 11, 29))
      refute event.top_cut_known?(100), tier
      assert_nil event.top_cut_for(100), tier
      assert_nil event.two_phase_structure_for(100), tier
    end
    refute build_tournament(tier: "regional", date: nil).top_cut_known?(100)
    assert_nil build_tournament(tier: "regional", date: nil).two_phase_structure_for(100)
  end

  # Variant #5, every row at both ends: a shifted boundary or a row read from its neighbour goes
  # red here.
  test "a Regional or International runs the handbook's two-phase structure" do
    rows = {
      [ 4, 8 ] => [ 3, 3, nil, nil ], [ 9, 16 ] => [ 4, 4, nil, 2 ], [ 17, 32 ] => [ 6, 6, nil, 4 ],
      [ 33, 64 ] => [ 7, 7, nil, 6 ], [ 65, 128 ] => [ 9, 7, 13, 8 ], [ 129, 256 ] => [ 10, 8, 16, 8 ],
      [ 257, 512 ] => [ 11, 8, 16, 8 ], [ 513, 1024 ] => [ 12, 8, 16, 8 ],
      [ 1025, 2048 ] => [ 13, 8, 16, 8 ], [ 2049, 4096 ] => [ 14, 8, 16, 8 ],
      [ 4097, 8192 ] => [ 15, 9, 19, 8 ]
    }
    %w[regional international].each do |tier|
      event = build_tournament(tier: tier, date: Date.new(2026, 3, 1))

      rows.each do |fields, values|
        fields.each do |field|
          assert_equal Tournament::TwoPhase.new(*values), event.two_phase_structure_for(field), "#{tier} field #{field}"
        end
      end
      assert_nil event.two_phase_structure_for(3)
      assert_nil event.two_phase_structure_for(8193)
      assert_nil event.two_phase_structure_for(nil)
      assert_nil event.swiss_rounds_for(700), "#{tier}: the league table is not asked"
    end
    assert_nil build_tournament(tier: "league_cup", date: Date.new(2026, 3, 1)).two_phase_structure_for(700)
  end

  test "division_field_for reads the event's column for the profile's division on the event's date" do
    stuttgart = build_tournament(tier: "league_challenge", date: Date.new(2026, 11, 29),
                                 junior_participant_count: 6, senior_participant_count: 8,
                                 masters_participant_count: 121)

    field = stuttgart.division_field_for(TournamentProfile.new(date_of_birth: Date.new(1992, 5, 1)))
    assert_equal Tournament::DivisionField.new(count: 121, division: "masters"), field
    assert_predicate field, :from_event?
    assert_equal 6, stuttgart.division_field_for(TournamentProfile.new(date_of_birth: Date.new(2016, 1, 1))).count
    assert_nil stuttgart.division_field_for(nil)
    assert_nil stuttgart.division_field_for(TournamentProfile.new(date_of_birth: nil))
    stuttgart.masters_participant_count = nil
    assert_nil stuttgart.division_field_for(TournamentProfile.new(date_of_birth: Date.new(1992, 5, 1)))
  end

  # Born in 2010: 16 during the 2026 season (Senior), 17 during the 2027 one (Masters). Asking
  # with today's date instead of the event's would read the wrong column on one side of the flip.
  test "division_field_for asks the division on the event's date, not today's" do
    profile = TournamentProfile.new(date_of_birth: Date.new(2010, 6, 1))
    counts = { senior_participant_count: 30, masters_participant_count: 90 }

    assert_equal 30, build_tournament(date: Date.new(2026, 8, 31), **counts).division_field_for(profile).count
    assert_equal 90, build_tournament(date: Date.new(2026, 9, 1), **counts).division_field_for(profile).count
  end

  # Every band of both 2027 tables, from the issue, at its last placement: paid at a field equal
  # to the kicker, 0 one player short. A table copied from the old grid or carrying the other
  # tier's kickers goes red here, where the acceptance examples alone would not see it.
  # Every band of every sourced table, at its last placement: paid at a field equal to the kicker,
  # 0 one player short. A table copied from another season or carrying another tier's kickers goes
  # red here, where the acceptance examples alone would not see it. Written out rather than read
  # back from CP_GRIDS, from the official pages (see the spec).
  league_challenge = [ [ 1, 15, 0 ], [ 2, 12, 4 ], [ 4, 10, 8 ], [ 8, 8, 14 ], [ 16, 6, 25 ], [ 32, 4, 48 ] ]
  league_cup = [ [ 1, 50, 0 ], [ 2, 40, 4 ], [ 4, 32, 8 ], [ 8, 25, 17 ], [ 16, 20, 48 ], [ 32, 16, 80 ], [ 64, 13, 128 ] ]
  {
    [ 2026, "league_challenge" ] => league_challenge,
    [ 2027, "league_challenge" ] => league_challenge,
    [ 2026, "league_cup" ] => league_cup,
    [ 2027, "league_cup" ] => league_cup,
    [ 2026, "regional" ] => [ [ 1, 350, 0 ], [ 2, 325, 4 ], [ 4, 300, 8 ], [ 8, 280, 17 ], [ 16, 200, 33 ], [ 32, 160, 65 ],
                             [ 64, 120, 129 ], [ 128, 80, 257 ], [ 256, 60, 513 ], [ 512, 40, 1025 ], [ 1024, 20, 2049 ] ],
    [ 2027, "regional" ] => [ [ 1, 350, 0 ], [ 2, 325, 4 ], [ 4, 300, 8 ], [ 8, 280, 17 ], [ 16, 200, 33 ], [ 32, 160, 65 ],
                             [ 64, 120, 129 ], [ 128, 80, 257 ], [ 256, 60, 513 ], [ 512, 45, 1025 ], [ 1024, 22, 2049 ] ],
    [ 2026, "international" ] => [ [ 1, 500, 0 ], [ 2, 480, 4 ], [ 4, 420, 8 ], [ 8, 380, 17 ], [ 16, 300, 33 ], [ 32, 240, 65 ],
                                  [ 64, 180, 129 ], [ 128, 140, 257 ], [ 256, 100, 513 ], [ 512, 80, 1025 ], [ 1024, 40, 2049 ] ],
    [ 2027, "international" ] => [ [ 1, 500, 0 ], [ 2, 480, 4 ], [ 4, 420, 8 ], [ 8, 380, 17 ], [ 16, 300, 33 ], [ 32, 240, 65 ],
                                  [ 64, 180, 129 ], [ 128, 140, 257 ], [ 256, 100, 513 ], [ 512, 85, 1025 ], [ 1024, 42, 2049 ] ]
  }.each do |(season, tier), bands|
    test "the #{season} #{tier} table pays each band at its kicker and nothing below it" do
      event = build_tournament(tier: tier, date: Date.new(season - 1, 11, 29))

      bands.each do |last_place, points, kicker|
        assert_equal points, event.championship_points_for(last_place, [ kicker, last_place ].max), "#{tier} #{last_place}"
        next if kicker.zero?

        assert_equal 0, event.championship_points_for(last_place, kicker - 1), "#{tier} #{last_place} one short"
      end
      first_unpaid = bands.last.first + 1
      assert_equal 0, event.championship_points_for(first_unpaid, 10_000), "#{tier} #{first_unpaid}: below the last band"
      assert_equal bands.last.first, event.paid_depth_for(10_000)
    end
  end

  # A band whose range starts one placement late or early pays the wrong band at its *first*
  # placement while its last placement still answers right, so the ranges are checked to tile 1..n.
  test "every sourced table's bands tile from 1st place without a gap or an overlap" do
    Tournament::CP_GRIDS.each do |season, tables|
      tables.each do |tier, bands|
        assert_equal 1, bands.first.first.begin, "#{season} #{tier}"
        bands.each_cons(2) do |(range, _, _), (following, _, _)|
          assert_equal range.end + 1, following.begin, "#{season} #{tier} after #{range}"
        end
      end
    end
  end

  test "a Regional pays each band from its first placement" do
    regional = build_tournament(tier: "regional", date: Date.new(2026, 11, 29))

    { 3 => 300, 5 => 280, 9 => 200, 17 => 160, 33 => 120, 65 => 80, 129 => 60, 257 => 45, 513 => 22 }.each do |placement, points|
      assert_equal points, regional.championship_points_for(placement, 5000), "#{placement}"
    end
    assert_equal 0, regional.championship_points_for(1025, 5000)
  end

  # The one place the two seasons differ: a 2026-08-31 Regional keeps 2026's 40, the next day's
  # pays 2027's 45.
  test "a Regional's 257th-512th band pays its own season's points across the boundary" do
    assert_equal 40, build_tournament(tier: "regional", date: Date.new(2026, 8, 31)).championship_points_for(300, 1100)
    assert_equal 45, build_tournament(tier: "regional", date: Date.new(2026, 9, 1)).championship_points_for(300, 1100)
    assert_equal 80, build_tournament(tier: "international", date: Date.new(2026, 8, 31)).championship_points_for(300, 1100)
    assert_equal 85, build_tournament(tier: "international", date: Date.new(2026, 9, 1)).championship_points_for(300, 1100)
  end

  test "a 700-player Masters field at a 2027 Regional is paid down to 256th" do
    regional = build_tournament(tier: "regional", date: Date.new(2026, 11, 29))

    assert_equal 256, regional.paid_depth_for(700)
    assert_equal 60, regional.championship_points_for(200, 700)
    assert_equal 0, regional.championship_points_for(300, 700), "257th-512th needs 1,025 players"
    assert_nil regional.championship_points_for(300, nil), "without a field, 300th proves only 300 players"
  end

  test "the 2027 season's last day answers, the 2028 season's first does not" do
    assert_equal 15, build_tournament(tier: "league_challenge", date: Date.new(2027, 8, 31)).championship_points_for(1, nil)
    assert_nil build_tournament(tier: "league_challenge", date: Date.new(2027, 9, 1)).championship_points_for(1, nil)
  end

  test "a placement below a cup's last band pays 0 without a field" do
    assert_equal 0, build_tournament(tier: "league_cup", date: Date.new(2026, 11, 29)).championship_points_for(65, nil)
  end

  # Assumption 2 of the spec: the field-unknown rule is "a kicker the placement proves", not a
  # special case for 1st place. Indistinguishable on the 2027 tables, so a synthetic one.
  test "without a field, any kicker no higher than the placement counts as met" do
    event = build_tournament(tier: "league_challenge", date: Date.new(2026, 11, 29))
    event.define_singleton_method(:cp_grid) { [ [ 1..2, 20, 0 ], [ 3..4, 10, 3 ] ] }

    assert_equal 10, event.championship_points_for(3, nil)
    assert_equal 10, event.championship_points_for(4, nil)
    assert_equal 0, event.championship_points_for(3, 2), "a known field below the kicker still pays 0"
  end

  # Handbook "Variant #2" (League Challenge) and "Variant #3" (League Cup), transcribed in
  # docs/superpowers/specs/2026-11-29-cp-grids-sourced-design.md. Both edges of every row.
  test "Swiss rounds change exactly at each official boundary, per league tier" do
    {
      "league_challenge" => { 4 => 3, 8 => 3, 9 => 4, 16 => 4, 17 => 5, 32 => 5, 33 => 6, 64 => 6,
                              65 => 7, 128 => 7, 129 => 8, 256 => 8, 257 => 9, 512 => 9, 513 => 10 },
      "league_cup" => { 4 => 3, 8 => 3, 9 => 4, 12 => 4, 13 => 5, 20 => 5, 21 => 5, 32 => 5, 33 => 6,
                        64 => 6, 65 => 7, 128 => 7, 129 => 8, 226 => 8, 227 => 9, 409 => 9, 410 => 10 }
    }.each do |tier, rows|
      event = build_tournament(tier: tier)
      rows.each { |field, rounds| assert_equal rounds, event.swiss_rounds_for(field), "#{tier} field #{field}" }
      assert_nil event.swiss_rounds_for(3), tier
    end
    %w[regional international worlds other].each do |tier|
      assert_nil build_tournament(tier: tier).swiss_rounds_for(50), tier
    end
  end

  # The rounds come from the handbook revisions that cover 2026 and 2027, like the cut: an event
  # a day before the 2026 season gets no rounds, the same event a day later does.
  test "Swiss rounds are said only for the seasons the handbook was read for" do
    %w[league_challenge league_cup].each do |tier|
      assert_nil build_tournament(tier: tier, date: Date.new(2025, 8, 31)).swiss_rounds_for(20), tier
      assert_equal 5, build_tournament(tier: tier, date: Date.new(2025, 9, 1)).swiss_rounds_for(20), tier
      assert_equal 5, build_tournament(tier: tier, date: Date.new(2027, 8, 31)).swiss_rounds_for(20), tier
      assert_nil build_tournament(tier: tier, date: Date.new(2027, 9, 1)).swiss_rounds_for(20), tier
      assert_nil build_tournament(tier: tier, date: nil).swiss_rounds_for(20), tier
    end
  end

  private

  def assert_equal_or_nil(expected, actual, message)
    expected.nil? ? assert_nil(actual, message) : assert_equal(expected, actual, message)
  end

  def build_tournament(attrs = {})
    Tournament.new({
      name: "Test Tournament",
      date: Date.current,
      tier: "regional",
      format: "expanded"
    }.merge(attrs))
  end
end
