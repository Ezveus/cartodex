# Plan — participation projection (#274)

Spec: `docs/superpowers/specs/2026-11-29-participation-projection-design.md`.

## Frozen contract

- `Tournaments::SwissProjection` — `app/services/tournaments/swiss_projection.rb`, plain Ruby, no
  Active Record, every number a `Rational` or an `Integer`.
  - `POINTS = { "win" => 3, "bye" => 3, "draw" => 1, "timeout" => 1, "loss" => 0 }`
  - `new(field:, rounds:, paid_depth:)`
  - `#players_at(wins)` → Rational, `N · C(R, wins) / 2^R` (0 outside 0..R)
  - `#at_least(wins)` → Rational
  - `#safe_wins` → Integer (0..R) or nil when no bracket fits
  - `#safe_points` → `3 · safe_wins` or nil
  - `#safe_placements` → `[first, last]` Integers, `round(at_least(w+1)) + 1`, `round(at_least(w))`
  - `#paid_share_below` → Rational in [0, 1], share of the `safe_wins − 1` bracket paid (nil when
    safe_wins is 0 or nil)
  - `#standing(points)` → `:in`, `:borderline` or `:out`
  - `.probability(wins_needed:, remaining:, win_rate:)` → Rational, `P(Bin(remaining, win_rate) ≥ wins_needed)`
- `Tournaments::EntryProjection < ApplicationService` — `app/services/tournaments/entry_projection.rb`
  - `DEFAULT_WIN_RATE = 50`, `WIN_RATE_RANGE = 1..99`
  - `call(entry:, tournament:, today:, win_rate:)` → `nil` or a `Result` (Data) with `swiss`,
    `rounds`, `points`, `record` (`[w, l, t]`), `rounds_played`, `remaining`, `missing_rounds`,
    `extra_rounds` (count of results past R), `wins_needed`, `draw_alternative` (points or nil),
    `win_rate` (Integer), `win_rate_error` (String or nil), `probability` (Rational or nil — nil when
    there is a gap).
  - nil when: placement present; `tournament.date < today`; `entry.swiss_rounds` nil;
    `entry.paid_depth` nil; `swiss.safe_wins` nil.
  - reads `entry.deck_results` as loaded (the controller preloads them) — no query of its own.
- Controller: `Tournaments::EntriesController#show` assigns
  `@projection = Tournaments::EntryProjection.call(entry: @entry, tournament: @tournament, today: Date.current, win_rate: params[:win_rate])`.
- View: `Tournaments::Entries::ProjectionSection.new(projection:, tournament:, entry:)` rendered by
  `ShowView` between the entry details and the results; `ShowView` takes `projection:` (default nil).
  Frame id `entry_projection`; GET form to `tournament_entry_path`, input `win_rate`
  (number, min 1, max 99, step 1), `data-turbo-action="advance"` on the frame.

## Lanes

One lane, implemented in this session: a service pair, a controller line and one component do not
split into two disjoint lanes worth a dispatch.

## Tests

- `test/services/tournaments/swiss_projection_test.rb` — exact Rational: Stuttgart numbers
  (safe 5, placements 9–27, share 13.9 %, P 7/64, 729/3125); an enumeration of every outcome of a
  real Swiss pairing (pair within score groups) on 4 players / 2 rounds and 8 players / 3 rounds
  equals `players_at` exactly; the binomial equals an enumeration of all 2^r win/loss sequences
  weighted by `p^w (1 − p)^(r − w)` for several (r, k, p); standing boundaries (13 borderline, 12 out,
  15 in, 14 borderline); no-AR guard (source never names ApplicationRecord / ActiveRecord / models).
- `test/services/tournaments/entry_projection_test.rb` — points per result incl. bye and timeout;
  rounds from `round`, not count (round 3 only recorded → gap rounds 1, 2); gaps → probability nil;
  rounds past R ignored and counted; nil on placement, on yesterday's event, on non-league tier, on
  field outside 4–226, on a season with no grid; shown on the event's own day; win-rate parsing
  (blank → 50 no error; "60" → 60; "0", "100", "6.5", "abc", Hash, Array → 50 with error);
  draw alternative shown when borderline/in, absent when out.
- `test/controllers/tournaments/entry_projection_view_test.rb` — the page renders the section with
  the Stuttgart sentences and "indicative"; `?win_rate=60` prints 23.3 %; nothing rendered for a
  past event / placement recorded / regional; nested `win_rate[a]=b` answers 200; flat query count
  unchanged versus the page without results.
- System test (both viewports): typing a win rate and submitting updates the probability inside the
  frame without leaving the page.
