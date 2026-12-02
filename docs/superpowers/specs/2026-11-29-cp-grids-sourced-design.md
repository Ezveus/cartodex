# Championship Points: the sourced grids and event structures (#273)

#272 shipped a season- and tier-keyed CP grid with only the 2027 League Challenge and League Cup
tables, every other (season, tier) answering `nil`. This change fills the pairs an official source
publishes, and replaces `Tournament::TOP_CUT_BANDS` (never sourced) with the structures the Play!
Pokémon Tournament Rules Handbook prints.

## What was read, and when (2026-11-29)

The championships.pokemon.com pages render client-side; they were read through headless Chrome
(`google-chrome-stable --headless=new --dump-dom --virtual-time-budget=25000`), Wayback snapshots
the same way. The handbook PDFs on www.pokemon.com are behind Imperva (a ~1 KB HTML refusal served
with HTTP 200); they were read from the Wayback Machine's raw (`id_`) copies with `pdftotext`.

| Source | Season | Read |
|---|---|---|
| `championships.pokemon.com/en-us/about/league-challenges-and-league-cup` | 2027 | live page, 2026-11-29 |
| same, Wayback `20251030150454` and `20260615212429` | 2026 | both snapshots |
| `championships.pokemon.com/en-us/about/pokemon-regional-and-special-championships` | 2027 | live page |
| same, Wayback `20251021141245` and `20260628221255` | 2026 | both snapshots |
| `championships.pokemon.com/en-us/about/international-championships` | 2027 | live page |
| same, Wayback `20250920044122` and `20260614201517` | 2026 | both snapshots |
| `championships.pokemon.com/en-us/about/world-championships` | 2026 (page not yet updated) | live page |
| `championships.pokemon.com/en-us/about/2027-season-changes` | 2027 | live page |
| Play! Pokémon Tournament Rules Handbook (`…/cms2/pdf/play-pokemon/rules/play-pokemon-tournament-rules-handbook-en.pdf`) | revisions "09.01.2025", "January 1, 2026", "September 1, 2026" | Wayback `20251011145234`, `20260301133913`, `20261117010810` |

Each season's two snapshots of a page carried the same table, so no table changed mid-season.

### Championship Points transcribed

Each page's table is headed "Placement / Kicker (# of competitors) / Championship Points" and is
stated to apply to Pokémon TCG, video game and GO alike.

**League Challenge**, 2026 and 2027 identical: 1st 15 (kicker 0), 2nd 12 (4), 3–4 10 (8),
5–8 8 (14), 9–16 6 (25), 17–32 4 (48).

**League Cup**, 2026 and 2027 identical: 1st 50 (0), 2nd 40 (4), 3–4 32 (8), 5–8 25 (17),
9–16 20 (48), 17–32 16 (80), 33–64 13 (128).

**Regional / Special Championships** — the page says Specials "offer the same Championship Point
payouts":

| Placement | Kicker | 2026 | 2027 |
|---|---|---|---|
| 1 | 0 | 350 | 350 |
| 2 | 4 | 325 | 325 |
| 3–4 | 8 | 300 | 300 |
| 5–8 | 17 | 280 | 280 |
| 9–16 | 33 | 200 | 200 |
| 17–32 | 65 | 160 | 160 |
| 33–64 | 129 | 120 | 120 |
| 65–128 | 257 | 80 | 80 |
| 129–256 | 513 | 60 | 60 |
| 257–512 | 1,025 | 40 | 45 |
| 513–1,024 | 2,049 | 20 | 22 |

**International Championships**:

| Placement | Kicker | 2026 | 2027 |
|---|---|---|---|
| 1 | 0 | 500 | 500 |
| 2 | 4 | 480 | 480 |
| 3–4 | 8 | 420 | 420 |
| 5–8 | 17 | 380 | 380 |
| 9–16 | 33 | 300 | 300 |
| 17–32 | 65 | 240 | 240 |
| 33–64 | 129 | 180 | 180 |
| 65–128 | 257 | 140 | 140 |
| 129–256 | 513 | 100 | 100 |
| 257–512 | 1,025 | 80 | 85 |
| 513–1,024 | 2,049 | 40 | 42 |

The 2027 changes page confirms the shape of that difference: CP were "updated for the 2027
Championship Series season to reward more Championship Points for lower-finishing competitors at
Regional and International Championships".

**World Championships** — no table. The Worlds page describes qualification, Travel Awards and
direct invites; no page, snapshot or handbook revision read publishes a CP payout for Worlds. The
`worlds` tier keeps answering `nil` in every season.

### What the issue hinted, checked

- The 257–512 band exists in the TCG regional grid (40 in 2026, 45 in 2027), and so does a
  513–1,024 band (20 / 22). The pre-#272 grid's `257+ → 0` was wrong on both.
- "The 2026 League Challenge kickers were 0/0/0/24/48/100" is **refuted**: both 2026 snapshots
  print 0/4/8/14/25/48, identical to 2027.
- 1st 350 / 2nd 325 / 17th–32nd 160 at Regionals are confirmed for both seasons.

### Event structures transcribed (Tournament Rules Handbook)

The three revisions print identical tables. §5.5.4 (§5.5.6 in the 2026-09-01 revision) maps TCG
events to structures: League Challenge → "Variant #2: TCG Swiss Rounds Only"; League Cup →
"Variant #3: TCG Single Day"; Regional and International Championships → "Variant #5: Two-Phase
Championship Format". Worlds is not in that table.

- **Variant #2 (League Challenge)**: no single-elimination round at any field. Swiss: 4–8 3,
  9–16 4, 17–32 5, 33–64 6, 65–128 7, 129–256 8, 257–512 9, 513+ 10.
- **Variant #3 (League Cup)**, Swiss / single-elimination rounds: 4–8 3/0, 9–12 4/2, 13–20 5/2,
  21–32 5/3, 33–64 6/3, 65–128 7/3, 129–226 8/3, 227–409 9/3, 410+ 10/3. Two single-elimination
  rounds are a top 4, three a top 8.
- **Variant #5 (Regional, International)**, per division: total Swiss / phase one / phase-two
  match-point threshold / phase two / top cut:

| Field | Total | Phase one | Threshold | Phase two | Top cut |
|---|---|---|---|---|---|
| 4–8 | 3 | 3 | — | 0 | none |
| 9–16 | 4 | 4 | — | 0 | asymmetrical top 2 |
| 17–32 | 6 | 6 | — | 0 | asymmetrical top 4 |
| 33–64 | 7 | 7 | — | 0 | asymmetrical top 6 |
| 65–128 | 9 | 7 | 13 | 2 | asymmetrical top 8 |
| 129–256 | 10 | 8 | 16 | 2 | asymmetrical top 8 |
| 257–512 | 11 | 8 | 16 | 3 | asymmetrical top 8 |
| 513–1,024 | 12 | 8 | 16 | 4 | asymmetrical top 8 |
| 1,025–2,048 | 13 | 8 | 16 | 5 | asymmetrical top 8 |
| 2,049–4,096 | 14 | 8 | 16 | 6 | asymmetrical top 8 |
| 4,097–8,192 | 15 | 9 | 19 | 6 | asymmetrical top 8 |

"The maximum number of competitors in an asymmetrical top cut is 16" for TCG (every revision; the
2026-09-01 one raises VGC and GO to 32). The handbook does not define how far below 16 a given
cut stops, so the app prints the nominal size and the cap and computes nothing further.

**`TOP_CUT_BANDS` is refuted.** It answered Top 16 for a 65–226 field, Top 32 up to 1,024 and Top
64 beyond. No TCG structure in any revision has a cut beyond 8 nominal / 16 asymmetrical.

## Design

### `Tournament::CP_GRIDS`

Gains `2026 => { league_challenge, league_cup, regional, international }` and, for 2027,
`regional` and `international`. Each table carries its source URL and the snapshot it came from in
a comment. No code changes: #272 built it to be data-only, and `#championship_points_for` /
`#paid_depth_for` are untouched.

### Structures — `Tournament::TOP_CUTS`, `TWO_PHASE_STRUCTURE`, `STRUCTURE_SEASONS`

- `TWO_PHASE_STRUCTURE` — Variant #5's rows, `[range, total, phase_one, threshold, top_cut]`.
- `TOP_CUTS` — per tier, `[range, cut]`: League Challenge `[1..∞, nil]` (Swiss only at every
  field); League Cup from Variant #3; Regional and International from `TWO_PHASE_STRUCTURE`.
- `STRUCTURE_SEASONS = [2026, 2027]` — the seasons the three handbook revisions read cover.
- `Tournament::TwoPhase = Data.define(:swiss_rounds, :phase_one_rounds, :phase_two_threshold,
  :top_cut)`.

Methods (`#top_cut_for` keeps its signature):

- `#top_cut_for(field)` → the cut size, or `nil` for "no cut" **or** "not sourced".
- `#top_cut_known?(field)` → whether the event's season and tier have a sourced table covering
  that field. This is what lets the page tell "no top cut" (a League Challenge) from "nobody
  sourced this" (Worlds, `other`, a 2025-season Regional), which a single `nil` cannot.
- `#two_phase_structure_for(field)` → `TwoPhase` at a Regional or International in a sourced
  season, else `nil`.
- `#asymmetrical_top_cut?` → true at the two-phase tiers.

`#swiss_rounds_for` and `#paid_depth_for` are not touched (#274 reads both for the league tiers).

### `Tournaments::Entries::FieldSummary#structure`

- A two-phase event: "12 Swiss rounds (8 in phase one, phase two from 16 match points), top 8
  (asymmetrical, at most 16). CP paid down to 256th." Below the phase-two line the rounds
  parenthesis is dropped, and at a field of 16 or fewer so is the cap ("top 2 (asymmetrical)"),
  which says nothing there.
- A league tier: unchanged wording, rounds from `#swiss_rounds_for`.
- The cut clause is printed only when `#top_cut_known?`; a tier or season with nothing sourced
  prints no cut clause rather than "no top cut". The rounds clause follows `SWISS_ROUNDS`, which
  #272 left unkeyed on season (a 2025-season League Challenge of 20 printed "5 Swiss rounds."
  alone); since the owner's answer it is season-keyed too, and that event prints nothing
  structural.
- The entry page prints "—" for an empty structure; the edit form's count hint falls back to its
  generic sentence.
- `#sentence` drops the arrow when the structure is empty.

## Assumptions

1. A "Special Championship" is catalogued under the `regional` tier (settled in the issue).
2. The kicker counts the player's **age division**, as #272 reads it: the pages say "# of
   competitors" and the handbook tables are "per age division".
3. The CP tables are the same for TCG and the other games, so the published table is the TCG one.
4. Two snapshots per season with identical tables mean the table held for the whole season.
5. The structure tables apply to the 2026 and 2027 seasons only: three revisions spanning
   2025-09-01 → 2026-09-01 agree, and nothing read covers 2025 or earlier.

## Owner may reverse

1. **The structure is season-keyed (2026–2027).** Alternative: unkeyed, applied to every event.
   A 2026-season League Challenge entry (field 20) prints the same under both:
   "5 Swiss rounds, no top cut. CP paid down to 8th." A 2025-season Regional with a 700-player
   Masters field prints nothing structural when keyed, "12 Swiss rounds (8 in phase one, phase two
   from 16 match points), top 8 (asymmetrical, at most 16)" when unkeyed — unsourced for that season.
2. **An asymmetrical cut prints its nominal size and its cap.** Alternatives: `nil` (marked not
   computable), or the nominal size alone. A 2027 Regional, 700 Masters: "…top 8 (asymmetrical,
   at most 16)" / no cut clause / "top 8 (indicative)".
3. **Worlds stays `nil`** for points and structure: nothing read publishes either.
4. **Not changed, reported:** #272's `SWISS_ROUNDS` is Variant #3 (League Cup), but a League
   Challenge runs Variant #2: a 13–16 field plays 4 rounds, not 5, and both tiers stop answering at
   226 where Variant #2 goes on to 9 and 10 rounds and Variant #3 to 9 and 10. #274 reads it, so the
   table is left as is. *Resolved on the batch's integration branch, on the owner's answer:*
   `SWISS_ROUNDS` is now keyed on tier, carries both variants in full and answers only within
   `STRUCTURE_SEASONS`.
