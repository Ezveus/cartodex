# Plan — sourced CP grids and event structures (#273)

Spec: `docs/superpowers/specs/2026-11-29-cp-grids-sourced-design.md`. One lane (model + one
component + tests): two lanes would cost more than they return.

## Steps

1. `app/models/tournament.rb`
   - `CP_GRIDS`: add 2026 `league_challenge`, `league_cup`, `regional`, `international`; 2027
     `regional`, `international`. A source comment beside each season's tables. Update the header
     comment (which tiers answer nil now).
   - Remove `TOP_CUT_BANDS`. Add `TWO_PHASE_STRUCTURE`, `TWO_PHASE_TIERS`, `TOP_CUTS`,
     `STRUCTURE_SEASONS`, `TwoPhase`.
   - `#top_cut_for(field)` reads `TOP_CUTS` through a private `#top_cut_band(field)`;
     add `#top_cut_known?(field)`, `#two_phase_structure_for(field)`, `#asymmetrical_top_cut?`,
     private `#structure_sourced?` (season in `STRUCTURE_SEASONS`, nil date → false).
   - `#swiss_rounds_for`, `#paid_depth_for`, `#championship_points_for`, `SWISS_ROUNDS` untouched.
2. `app/views/components/tournaments/entries/field_summary.rb` — two-phase wording, cut clause only
   when known, `#sentence` without arrow on an empty structure.
3. Comments naming `TOP_CUT_BANDS`: `app/services/archetypes/performance.rb`,
   `docs/architecture/archetype-metagame.md`; CLAUDE.md's CP paragraph.
4. Tests
   - `test/models/tournament_test.rb`: every band of the four new tiers' tables per season, at its
     last placement, paid at the kicker and 0 one short (the #272 pattern); 2026-08-31 vs
     2026-09-01 at Regional 257–512 (40 vs 45); Worlds and `other` nil in both seasons; 2025 season
     nil for all tiers; top cut per tier at each boundary; `top_cut_known?` per tier and season;
     `two_phase_structure_for` at each Variant #5 boundary; nil date.
   - `test/components/tournaments/entries/field_summary_test.rb`: two-phase sentence above and below
     phase two, League Cup top 4/top 8, Worlds no structure clause, empty structure sentence.
   - `test/models/tournament_entry_test.rb`: the `standard_top_cut` expectations move to the
     handbook values.

Run: `bin/rails test test/models/tournament_test.rb test/models/tournament_entry_test.rb
test/components/tournaments/entries/field_summary_test.rb`, then the full suite.
