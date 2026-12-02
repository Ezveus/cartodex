# Participation in progress: the record still needed to reach the paid places (#274)

> **Changed on the batch integration branch (owner's answer, 2026-12-02):** `SWISS_ROUNDS` is now
> keyed on tier — handbook Variant #2 for a League Challenge, Variant #3 for a League Cup, both
> open-ended (513+ and 410+ play 10 rounds) — and `#swiss_rounds_for` answers only within
> `STRUCTURE_SEASONS` (2026, 2027). Where this document says "4–226" or counts "446 official
> (tier, field) pairs", it describes the table as first shipped.

## What it does

On a participation whose event is today or later and whose placement is not recorded yet, the entry
page (`/tournaments/:tournament_id/entries/:id`) shows an **indicative** projection:

1. **The record that reaches the paid places**, from the division field, the Swiss rounds and the
   paid depth #272 resolves (`TournamentEntry#field_size`, `#swiss_rounds`, `#paid_depth`).
2. **What remains from the current record**, read from the attached `deck_results` by their `round`.
3. **P(reaching it)** for a per-match win rate the reader types on the page (a GET parameter,
   `win_rate`, 50 % by default, nothing stored).

It renders nothing when #272 gives no rounds count or no paid depth (anything but a League Challenge
or a League Cup, a field outside 4–226, a season with no sourced grid), once a placement is recorded,
or once the event's date has passed (`tournament.date < Date.current`, Europe/Paris — the app's zone).

## The model

All of the arithmetic lives in `Tournaments::SwissProjection`, a plain-Ruby class that never
references Active Record and computes in exact `Rational` — the rule `Decks::Odds::Deal` follows
(`docs/architecture/deck-odds.md`). `Tournaments::EntryProjection` reads the entry and hands it plain
integers; it does no arithmetic of its own beyond summing Swiss points. No JavaScript computes
anything.

### Swiss points

`win` and `bye` 3, `draw` and `timeout` 1 (an unfinished match is a tie under Play! rules), `loss` 0
(`SwissProjection::POINTS`). A record is printed W-L-T with a bye counted as a win and a timeout as a
tie, as Play! records print it.

### The line: an ideal Swiss

With `N` players and `R` rounds and no draws, an ideal Swiss leaves `N · C(R, k) / 2^R` players at
`k` wins. It is exact when `N = 2^R` (every score group is even every round — checked in the tests by
enumerating every outcome of a real pairing on 4 and 8 players) and the proportional scaling of it
otherwise. Measured on the motivating case, *Régio Stuttgart - Challenge 2* (League Challenge, Masters
field 121, 7 rounds, CP paid down to 32nd):

| wins | players at it | at least this many wins |
|---|---|---|
| 7 | 0.95 | 0.95 |
| 6 | 6.62 | 7.56 |
| 5 | 19.85 | 27.41 |
| 4 | 33.09 | 60.50 |

- **Safe wins** = the fewest wins whose whole bracket lies within the paid depth: the least `w` with
  `at_least(w) ≤ paid_depth` — 5 at Stuttgart (27.41 ≤ 32; 60.50 > 32). Safe points = `3 · w` = 15.
- The safe bracket lands around `round(at_least(w + 1)) + 1` to `round(at_least(w))`: 9th–27th.
- **Standing of a final points total P**: `in` when `P ≥ safe points`; `borderline` when it lies
  strictly between the safe bracket and the one below (`3(w − 1) < P < 3w`, e.g. 4-2-1 = 13) **and**
  a paid place is left below the line's bracket (`at_least(w) < paid_depth`); `partly` for exactly
  the bracket below's total (`3(w − 1)`) under the same condition, printed with its paid share
  ("12 pts, about 14 % of its bracket paid"); `out` otherwise. `partly` exists because the
  adversarial review found the page calling a 48-player League Cup's 4-2 "out" beside "paid for
  about 96 % of its bracket" — 151 of the 446 official (tier, field) pairs pay more than half of
  that bracket. The bracket just below is paid only in part, and the page says by how much:
  `(paid_depth − at_least(w)) / players_at(w − 1)`, in [0, 1) by construction — 13.9 % of 4-3
  records at Stuttgart, printed "about 14 %", and "less than 1 %" under one per cent (League
  Challenge 220: 0.42 %). That is the issue's "5-2 in, 4-2-1 borderline, 4-3 almost always out".
- **No room below the line.** On 7 of the 446 official (tier, field) pairs (League Challenge 4, 8, 16, 32; League Cup 4, 8, 128) the line's bracket fills the
  paid places exactly (League Challenge 16: 3-2 is 4th–8th of 8 paid). With the per-tier tables
  (note above), measured on fields 4–2000: League Challenge 4, 8, 32 and League Cup 4, 8, 128 —
  a League Challenge of 16 plays 4 rounds and has room below its line. A total under the line then
  ranks behind every paid place, so nothing is borderline and the page says "Nothing below it is
  paid" instead of "about 0 %" beside a borderline band (found by the truthfulness review).
- A placement range whose two ends coincide prints once ("around 2nd", League Challenge 4).

### What remains

- **Rounds played** = the highest recorded `round` that is a Swiss round (`≤ R`). Never a count of
  results.
- **A gap** (a Swiss round below the highest with no result — e.g. rounds 1 and 3 recorded) is not
  guessed: the "what remains" half is replaced by a sentence naming the missing rounds ("Round 2 has
  no result: record it to see what remains."). The line (the first half) does not depend on the
  results and is still shown. A gap is a round somebody forgot (#275 offers highest + 1, never the
  lowest free number), and any value put in its place would move the target by up to 3 points.
- **Rounds past `R`** are not Swiss rounds (a League Cup's top cut, or a field typed wrong) and are
  not counted; the page says so when there are any.
- **Wins needed** = `ceil((safe points − points) / 3)` over the `R − rounds played` remaining rounds:
  at 0-1, 5 wins in 6. When it is at least one, the draw alternative is printed beside it — one win
  fewer and one draw, with the total and its standing — only when that total is `in` or
  `borderline`: at 0-1, "or 4 wins and 1 draw: 13 pts, borderline". That total is always the line
  or one of the two totals just below it, so it is left out only where nothing below the line is
  paid; one win short reads "or 1 draw".
- At 0 wins needed the record already reaches the line; above the remaining rounds it no longer can
  by this model, and the page says "out of reach" with no chance row (it would read 0 %) — but it
  also says what winning every remaining round still makes and where that stands, because a
  borderline total may still be possible (Stuttgart 0-2-1: 13 pts, borderline; found by the
  truthfulness review). The chance row is likewise absent on a gap and once the Swiss is complete.
- With every Swiss round recorded the page prints the final Swiss record and its standing, until the
  placement is recorded or the day ends.

### P(reaching it)

`P(Binomial(remaining, p) ≥ wins needed)`, with `p` the typed win rate, in exact `Rational`. Draws
are not modelled in the probability (a match is a win or not), and neither are byes in rounds not yet
played. At 0-1 with 6 remaining and 5 needed: 7/64 = 10.9 % at 50 %, 729/3125 = 23.3 % at 60 %,
31.9 % at 65 % — the issue's 11 / 23 / 32 %.

### The win rate

`?win_rate=` a whole percentage, 1..99 (`EntryProjection::WIN_RATE_RANGE`), default 50
(`DEFAULT_WIN_RATE`). Blank is the default; anything else — a decimal, 0, 100, a hash or an array —
is refused with a sentence and the default is used. Read with `to_s` first, the `Decks::Odds::Combo`
rule: a nested parameter must not become a 500. The form is a GET inside the `entry_projection`
Turbo Frame (`data-turbo-action="advance"`), so the page does not scroll and the address keeps the
value across a reload.

## Assumptions

- The ideal-Swiss line ignores draws, drops, byes and tiebreakers; the page says "indicative" and
  names what it ignores.
- "The event date has passed" is read in the app's time zone (Europe/Paris): the projection shows
  on the event's day and disappears the next.
- The participation page is owner-only (`TournamentEntryPolicy`), so no public surface and no rate
  limit is added; the computation is a few dozen Rational operations.
- No migration, no column, nothing persisted.

## Owner may reverse

1. **The line** — chosen: safe = fewest wins whose whole bracket is paid; totals between brackets
   borderline; the straddling bracket `out` with its paid share printed. Stuttgart: 5-2 in, 4-2-1
   borderline, 4-3 partly paid (13.9 %). The chance is computed for the line only: at a 48-player
   League Cup at 1-1 it reads 6.3 % (4 wins in 4) while the 4-2 bracket, 96 % paid, needs 3 wins in
   4 (31.3 %). Alternatives: (b) a record is in when the middle of its
   bracket is paid — same answer at Stuttgart (4-3's middle is 44th), differs when the straddling
   bracket is more than half paid (151 of 446 official pairs; League Cup 48: the line drops to 4-2
   and the 1-1 chance to 31.3 %); (c) in when any part of its bracket is paid — 4-3 becomes "in"
   and the target drops to 4 wins in 6 (P = 34.4 % at 50 %), contradicting the issue.
2. **A gap in the rounds** — chosen: refuse "what remains", naming the rounds. Alternatives: (b) a
   missing round counts as a loss (rounds 1 L and 3 W → 3 pts after 3 rounds, 4 wins needed in 4);
   (c) a missing round counts as still to play (needs a count, which the owner ruled out). At
   Stuttgart (round 1 only) all three agree.
3. **Draws in P** — chosen: win or not, the issue's binomial. Alternative: a second parameter (draw
   rate) and a trinomial over points; Stuttgart's 10.9 % would rise by the probability of 4 wins
   and 1 draw.
4. **Win-rate bounds** — chosen: whole percentages 1..99, a refusal sentence otherwise. Alternative:
   0..100 (both trivial: P is 0 or 1).
