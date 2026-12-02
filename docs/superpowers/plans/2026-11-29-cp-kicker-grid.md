# Plan — #272 CP kicker grid

Spec: `docs/superpowers/specs/2026-11-29-cp-kicker-grid-design.md`. One lane (model + views + JS
are small and entangled; a second lane would share `form.rb`).

1. `Tournament`: replace `CP_REFERENCE` with `CP_GRIDS` (2027 LC + LC tables), add `SWISS_ROUNDS`,
   `SWISS_ROUND_TIERS`, `DivisionField`, `#season_year`, `#cp_grid`,
   `#championship_points_for(placement, field)`, `#paid_depth_for(field)`,
   `#swiss_rounds_for(field)`, `#top_cut_for(field)`, `#division_field_for(profile)`.
   Tests in `test/models/tournament_test.rb`: every acceptance example (Junior 6 / place 3 → 0,
   Senior 8 / place 4 → 10, Masters 121 / place 33 → 0, 1st without field → 15 / 50, 2nd without
   field → nil), kicker boundary (field == kicker → paid, kicker − 1 → 0), beyond last band → 0,
   regional / international / worlds / other / 2026-08-31 → nil, 2026-09-01 → grid, rounds bounds
   (3, 4, 8, 226, 227), LC top cut nil at 2000, paid depth.
2. `TournamentEntry`: `#division_field`, `#field_size`, `#swiss_rounds`, `#paid_depth`; rewrite
   `#suggested_championship_points`, `#standard_top_cut`, `#placement_within_participant_count`.
   Tests: each resolution branch (event column, profile without DOB → fallback, no profile →
   fallback, event column empty → fallback, nothing → nil), division flip between today and the
   event date (born such that Senior today / Masters on a 2026-09-01+ event), Stuttgart 135 →
   121 and validation against 121, event size change moves the suggestion.
3. Views: `ShowView` (Participants, Structure, placement `/ N`, CP), `MineView#placement_label`
   (reads `field_size`; controller preloads profile), `Form` (option data attributes, hidden group,
   resolved paragraph, hints), `Tournaments::Entries::FieldSummary` (one sentence, used by show and
   form). Controller tests: show prints `/ 121` for a stored 135; form hides the input and writes
   option attributes; mine lists `/ 121`.
4. `app/javascript/controllers/entry_field_controller.js` + Vitest test; system test switching the
   profile on both viewports.
5. Comments made false (standings_import_plan.rb ×2, three tests, limitless-imports.md ×2),
   `docs/architecture/tournaments-and-standings.md`, CLAUDE.md:142.

Test DB: one worktree, serialised runs.
