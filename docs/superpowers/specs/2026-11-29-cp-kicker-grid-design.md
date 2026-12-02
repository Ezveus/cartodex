# Championship Points: kicker-aware, per-division, per-season suggestion (#272)

## Problem, measured

On the development copy of 2026-11-29, *Régio Stuttgart - Challenge 2* (tournament 468,
2026-11-29, `league_challenge`) holds **6 Junior / 8 Senior / 121 Masters**. Its one participation
(entry 12) stores `participant_count = 135`, has a profile born in 1992 (Masters) and no placement
yet. Before this change its page reads "Participants 135", "Top cut (indicative): Top 16", and a
1st place would have suggested **0 CP** — `CP_REFERENCE["league_challenge"]` was `[[1..∞, 0]]`.

Catalogued (non-online) events by tier in that copy: regional 26, other 7, international 5,
league_challenge 3, worlds 2, league_cup 1. All 12 entries carry a profile and a stored
`participant_count`.

## Decisions taken by the owner (issue, 2026-11-29)

No source, no suggestion; the event's division column wins everywhere and
`entry.participant_count` is a fallback only; the form follows the profile select without a
reload; 1st place is suggested without a field; the in-progress projection is #274.

## Design

### The grid — `Tournament::CP_GRIDS`

`{ season_year => { tier => [ [range, points, kicker], … ] } }`, with only
`2027 => { "league_challenge", "league_cup" }` filled from the official page (issue body). Adding
a (season, tier) is a data-only change (#273). The season is
`TournamentProfile.current_season_year(date)`, reached through `Tournament#season_year`.

`Tournament#championship_points_for(placement, field)`:

- no grid for (season, tier) → `nil` (Regional, International, Worlds, `other`, any event before
  2026-09-01);
- placement beyond the last band → `0`;
- the band's kicker is **met** when the field is at least the kicker → band points; not met → `0`;
- field unknown → the placement is a lower bound of the field, so a kicker `≤ placement` is met
  (1st place, kicker 0, is the only such band in the 2027 tables); otherwise `nil`.

`Tournament#paid_depth_for(field)` — the last placement of the deepest band whose kicker the field
meets (`nil` without a grid or a field). `Tournament#swiss_rounds_for(field)` — the official
rounds table (4–8 → 3 … 129–226 → 8), League Challenge and League Cup only, `nil` outside 4–226.
*(Since replaced on the batch integration branch: one handbook table per league tier, open-ended,
and `nil` outside `STRUCTURE_SEASONS` — see `Tournament::SWISS_ROUNDS`.)*
`Tournament#top_cut_for(field)` — League Challenge `nil` always; other tiers `TOP_CUT_BANDS` as
before (unverified, #273).

### One resolved field — `Tournament::DivisionField`

`Data.define(:count, :division)`: `division` is the division name (`"masters"`) when the number was
read off the event, `nil` when it is the entry's own fallback.

- `Tournament#division_field_for(profile)` — the event's column for
  `profile.division(on: date)`, or `nil` (no profile, no date of birth, column empty).
- `TournamentEntry#division_field` — that, else `DivisionField.new(participant_count, nil)`, else
  `nil`. `TournamentEntry#field_size` is its `count`.

Every reader goes through it: `suggested_championship_points`, `standard_top_cut`,
`swiss_rounds`, `paid_depth`, `placement_within_participant_count`, the entry page and the
"My tournaments" line. The stored column is never written by this change.

### The form

The participant-count group stays in the DOM and is hidden (`hidden` attribute) whenever the
selected profile resolves a field from the event; a sibling paragraph shows the server's sentence
instead. Each profile `<option>` carries `data-field-summary` (the sentence) when it resolves, and
nothing otherwise ("— None —" never does). `entry_field_controller.js` reads the selected option's
attribute on `change` and on `connect`, and toggles the two — it computes nothing.

## Assumptions (not settled by the ticket)

1. A placement beyond the last band answers 0 **even with no field** — no field size can make it
   pay, so 0 is not a guess.
2. The field-unknown rule is written generically ("kicker ≤ placement is met") rather than as a
   1st-place special case; on the 2027 tables the two are identical.
3. The placement refusal names the resolved number and, when it came from the event, the division
   ("can't be greater than the Masters field size recorded on the event (121)"), because the input
   it would otherwise point at is hidden.
4. The form's CP hint is computed from the saved entry and says so ("Reference CP as saved (4th
   place, Misty): 10"), because the profile select and the placement input move live and it does
   not; while the entry carries unsaved changes (a refused submission) it falls back to a generic
   sentence. The fallback input's hint words the stored count's structure. The per-option sentence
   carries the structure for resolved profiles.
6. The form resolves the selected profile among the reader's own profiles only, so a refused
   submission posting another member's profile id reveals nothing about that profile.
5. A League Cup keeps a top cut from `TOP_CUT_BANDS` on its division field (the ticket keeps the
   bands for every tier but League Challenge).

## Owner may reverse

- **Placement validation follows the event.** Lowering an event's division size below a recorded
  placement makes that entry unsavable (deck, CP, anything) until the placement is corrected or the
  profile dropped — the rule `TournamentStanding` already has. The event's sizes are edited by its
  creator or an admin, who may be another member than the entry's owner. Alternatives: validate
  against the stored count only (Stuttgart: a 130th Masters placement would save against 135 and
  display "/ 121"); or skip the check when the event's number changed after the entry was saved
  (needs a timestamp neither table carries).
