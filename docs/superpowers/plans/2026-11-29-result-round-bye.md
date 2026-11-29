# Plan — round per participation, bye result (#275)

Spec: `docs/superpowers/specs/2026-11-29-result-round-bye-design.md`.

## Frozen contract

- Migration `db/migrate/20261129100000_add_round_to_deck_results.rb`, class
  `AddRoundToDeckResults`: `add_column :deck_results, :round, :integer`; `backfill` (public,
  `execute` of the ROW_NUMBER update); partial unique index
  `index_deck_results_on_tournament_entry_id_and_round` on `[:tournament_entry_id, :round]`
  `where: "tournament_entry_id IS NOT NULL AND round IS NOT NULL"`; check constraints
  `deck_results_round_within_participation` (`(tournament_entry_id IS NULL AND round IS NULL) OR
  (tournament_entry_id IS NOT NULL AND round IS NOT NULL AND round > 0)`) and
  `deck_results_bye_within_participation` (`result <> 'bye' OR tournament_entry_id IS NOT NULL`). Order in `change`: column, backfill (`up` only), index, constraints.
- `DeckResult::GAME_RESULTS = %w[win loss draw timeout]`, `DeckResult::RESULTS = GAME_RESULTS +
  %w[bye]` (frozen), `DeckResult::BYE = "bye"`.
- `DeckResult.games` scope (`where.not(result: BYE)`), `DeckResult.in_round_order` (`order(:round,
  :id)`), `DeckResult#bye?`, `DeckResult.next_rounds(results)` → Hash `{ tournament_entry_id =>
  Integer }` over an in-memory enumerable (max round + 1); an entry with no result is absent, callers
  `fetch(entry.id, 1)`.
- `Decks::VersionPeriods`: a bye dates the period but is not in `results` (the "N matches" count).
- Model: `before_validation :strip_bye` (before `derive_result_from_score`),
  `:clear_round_outside_participation`; validations: round
  presence + integer > 0 + uniqueness scoped to `tournament_entry_id` when `tournament_entry_id`
  present; `:bye_within_participation` (error on `:result`, "can only be a bye within a tournament
  participation").
- `Deck#result_counts` keyed on `GAME_RESULTS`; `Deck#archetype_breakdown` skips byes.
- `TournamentEntry`: `has_many :deck_results` (no `dependent:`), `before_destroy :release_results`.
- `Tournaments::ResultAttacher.call(entry:, result_ids:)` (ApplicationService,
  `serialized_transaction`) — replaces the `update_all` in `attach_results`.
- `detach_result`: refuses a bye (redirect + alert `"A bye only exists within its participation:
  delete it instead."`), else `update!(tournament_entry_id: nil)`.
- Params: `:round` added to `DeckResultsController#result_params` and
  `Api::DeckResultsController#deck_result_params`. API create answers adds `round`,
  `tournament_entry_id`, `next_round`.
- `DeckResults::ResultFields.new(result: nil, entries: [], next_rounds: {})`, yielding a block for
  the opponent fields. Field names: `deck_result[tournament_entry_id]` (select), `deck_result[round]`
  (number, min 1). Stimulus `match-result` targets added: `entrySelect`, `roundGroup`, `roundInput`,
  `byeHidden` (format group, score section, opponent wrapper — every element hidden on a bye),
  `byeButton` is the Bye result button (it is also a `resultBtn`). Action
  `change->match-result#selectEntry`. The modal reads the select and round through
  `#fieldValue("tournament_entry_id")`/`#fieldValue("round")`.
- `Ui::StatusBadge::VARIANTS["bye"] = "neutral"`; CSS `--bye`/`--bye-bg` tokens and
  `.result-bye.active`; styleguide `RESULTS` gains `[ "bye", "Exempt" ]`.

## Lanes

**Server lane** (worktree `result-round-bye`): migration, `db/schema.rb`, `app/models/deck_result.rb`,
`app/models/deck.rb`, `app/models/tournament_entry.rb`, `app/services/tournaments/result_attacher.rb`,
`app/controllers/tournaments/entries_controller.rb`, `app/controllers/deck_results_controller.rb`,
`app/controllers/api/deck_results_controller.rb`, `app/controllers/deck_versions_controller.rb`,
`app/controllers/decks_controller.rb` (only if needed), and their tests under `test/models`,
`test/services`, `test/controllers`, plus `test/fixtures`.

**View lane** (worktree `result-round-bye-views`, its own DB): `app/views/components/deck_results/*`,
`app/views/components/decks/{result_modal,stats_view,version_summary_table,matchups_view,
archetype_breakdown_table,show_view}.rb`, `app/views/components/deck_versions/index_view.rb`,
`app/views/components/tournaments/entries/show_view.rb` (`results_section` only),
`app/views/components/ui/status_badge.rb`, `app/views/components/styleguide/page_view.rb`,
`app/javascript/controllers/{match_result,result_modal}_controller.js`,
`app/assets/stylesheets/application.css`, `test/components/**`, `test/javascript/**`,
`test/system/**`. The view lane reads the frozen model contract; it may stub nothing in the model.

## Tests to write (amended by the adversary's list below)

Model: round required/positive/unique per entry; cleared without entry; bye refused without entry;
bye strips archetype/score/format; `next_rounds`; `games`; `result_counts` ignores bye;
`archetype_breakdown` opens no Unknown row for a bye; `win_rate`/`hot?` unchanged by a bye; CHECK
constraints refuse `update_columns`/`insert_all` that break them; partial index refuses a
duplicate via `update_column`. Migration backfill: order, NULL played_at last, tie on played_at
broken by created_at then id, results without entry untouched, numbering per entry independent.
Entry: destroy deletes byes, detaches others with round NULL. Attacher: next rounds after the
existing max, attach order, results of another deck ignored. Controllers: detach clears round,
detach a bye refused, attach numbers, API accepts/returns round and bye and next_round, API refuses
a bye without entry, edit permits round. Views: stats total/win rate exclude bye, version summary
win rate excludes bye, matchups total excludes bye, breakdown, version history record, entry page
round order, result badge. JS: `match-result` round/bye toggles, modal payload carries round,
next_round written back. System: log a bye through the modal at both widths.

## Adversary's list (phase 3) — every row gets a test

Each row of the plan adversary's report is assigned below; the test must fail when its decision is
implemented wrong, not merely pass when it is right.

Server lane:
1. Bye with a BO3 score `"WW"`, `match_format: "bo3"`, an archetype → saved as `bye`, score nil,
   `bo1`, archetype nil (model), and the same payload through the API answers 201 `"result": "bye"`.
2. `next_rounds` over rounds 1 and 3 of one entry → 4 (not 2); an entry with no result is absent.
3. Backfill: rows given a round are cleared (`update_all(round: nil)` with the CHECK lifted for the
   test) before `AddRoundToDeckResults.new.backfill`; equal `played_at` with `created_at` opposite to
   id order; equal `played_at` and `created_at` (id decides); NULL `played_at` with the lowest id
   numbered last; two entries numbered independently; free results left NULL.
4. Attacher: entry holds rounds 1-2; attach three in an order where played_at ≠ id order and one
   NULL `played_at` with the lowest id → rounds 3, 4, 5 in played order, NULL last. A result already
   on entry B posted to A's attach stays on B at its round.
5. CHECKs: one test per branch, each asserting the error message names the constraint
   (`update_columns(round: 0)`; `update_columns(tournament_entry_id: nil)` keeping the round;
   `update_columns(round: nil)` keeping the entry; `update_columns(result: "bye", tournament_entry_id:
   nil, round: nil)`). The partial index refuses a duplicate round via `update_columns`.
6. Entry destroy: losses rounds 1-3 + bye round 4 → count −1, losses detached with round nil; the
   same through `User#destroy`.
7. API: post round 1 → `next_round` 2; with rounds 1 and 3, post 4 → 5; no participation →
   `next_round` null, `round` null; a bye without participation → 422.
8. Detach clears the round; detaching a bye redirects with the alert and changes nothing.
9. `VersionPeriods`: one win + one bye → `results == 1`.
10. `Deck#result_counts` has no `"bye"` key; `win_rate`/`hot?` unchanged by a bye;
    `archetype_breakdown` with only a bye is empty.

View lane:
11. Deck page modal: entry with no result → `option[data-next-round="1"]`; entry with rounds 1 and 3
    → `"4"`; literal query count of the multi-participation flat-cost setup pinned with results that
    carry rounds (measured on the base commit first).
12. Edit form: the round-2 result's own entry option carries `data-next-round="2"`, another entry its
    own next round.
13. Version history record cell exactly `"1 / 0 / 0 / 0"` for a win + a bye; its "N matches" label
    reads 1.
14. Stats page with a win and a bye: "total" stat 1, win rate 100%, version row win-rate cell 100%;
    no "Unknown" row on stats or matchups; matchups total equals the game count.
15. Entry page: rows by round then id whatever `played_at`/id order, Round column printed; a bye row
    has a delete form to `deck_deck_result_path`, no detach form, `span.badge.badge-neutral` "Bye",
    match cell "—".
16. Component: `ResultFields.new(entries: [])` renders Bye hidden; with a bye result, every
    `byeHidden` target hidden at first paint.
17. Vitest `match-result`: Bye hidden with no participation; selecting one shows Bye and the round
    filled with the option's next round; clearing it while Bye is picked clears the result; picking
    Bye hides format/score/opponent.
18. Vitest or system: the modal's request carries `tournament_entry_id` and `round`, and writes the
    answer's `next_round` onto the option. System test (both widths): log a bye through the modal.
