# A round number per participation, and a bye result (#275)

Split out of #274, which projects a participation's Swiss record and needs to know which round a
result was and to count a bye. Both are data-model changes to every result.

## Measured

On a copy of the development database taken 2026-11-29 (SQLite 3.54.0, so window functions and
`CHECK` constraints are available):

- 207 `deck_results`, 45 of them attached to a participation, over 10 participations (1 to 8
  results each). 0 attached results have a NULL `played_at`; the backfill's NULL-last clause is
  there for correctness, not for this data.
- Results by value: 104 win, 92 loss, 8 draw, 3 timeout. No other value exists.
- The motivating case, *Régio Stuttgart - Challenge 2* (entry 12), holds three BO1 losses played
  10:25, 11:08 and 11:46; the backfill numbers them 1, 2, 3.
- Every participation's results, ordered by `played_at`, `created_at`, `id`, come out in the order
  they were played: no tie on `played_at` exists in the attached rows.

## Rounds

- New nullable integer `deck_results.round`. **Required and > 0 when `tournament_entry_id` is
  present**; a result outside a participation has none.
- **`DeckResult` clears `round` itself whenever `tournament_entry_id` is nil** (`before_validation`),
  rather than refusing a stray round: the edit form, `detach_result` and an API client clearing the
  tournament would otherwise each have to remember to send `round: nil`, and the edit form's round
  field is hidden — not removed — when the tournament select goes back to "— None —".
- **Unique within a participation**: a uniqueness validation scoped to `tournament_entry_id` for the
  readable error, and a partial UNIQUE index `index_deck_results_on_tournament_entry_id_and_round`
  on `(tournament_entry_id, round) WHERE tournament_entry_id IS NOT NULL AND round IS NOT NULL`
  (partial for the reason every partial index in this schema is: SQLite treats NULLs as distinct).
- **A `CHECK` constraint backs the rule for writes that skip validation**:
  `deck_results_round_within_participation` = `(tournament_entry_id IS NULL AND round IS NULL) OR
  (tournament_entry_id IS NOT NULL AND round IS NOT NULL AND round > 0)` — both directions, so a
  tournament result with no round is refused too; the backfill runs before it is added. The
  `round IS NOT NULL` is not redundant: without it, a NULL round makes the second branch NULL, and
  SQLite accepts a CHECK that evaluates to NULL (caught by the server lane's test). Two existing writers skip callbacks: `TournamentEntry has_many :deck_results,
  dependent: :nullify` (an `update_all` of `tournament_entry_id` alone, which would leave a round
  behind) and `Tournaments::EntriesController#attach_results`'s `update_all`. Both are rewritten
  (below); the constraint is what makes a third one fail loudly instead of leaving a round on a
  result outside any tournament, which #274 would then count.
- One match is one round whatever its `match_format`. A round is at most `DeckResult::MAX_ROUND`
  (99): past the column's 64 bits a pasted number raised `RangeError` out of the uniqueness query, an
  unrescued 500 on the edit form and the API (found by the adversarial review).
- **Backfill** in the migration: each participation's results numbered 1..n by
  `ROW_NUMBER() OVER (PARTITION BY tournament_entry_id ORDER BY played_at IS NULL, played_at,
  created_at, id)`. Results without a participation stay NULL. The backfill is a public method of
  the migration, tested directly, as `CreateDeckVersions#backfill` is (CI loads the schema and never
  runs a migration).
- **"Next free round" is the participation's highest round + 1** (1 when it has none). It is
  computed on the server, by one method, `DeckResult.next_rounds(results)` → `{ entry_id => n }`
  (a participation with no result is absent, and callers read it with `fetch(id, 1)`),
  over results already in memory: the deck page preloads `deck_results`, so the modal's prefill
  costs no query and the page's pinned query count does not move.
- **Bulk attach** (`attach_results`) numbers rounds itself, as the owner decided: the selected
  results take the participation's next free rounds, ordered by `played_at` (NULL last),
  `created_at`, `id` — the backfill's order. It moves into `Tournaments::ResultAttacher`, inside
  `serialized_transaction`: two attaches to one participation would otherwise both read the same
  highest round and the second would hit the unique index as a 500.
- **Detaching** a result sets its round back to NULL (the model's clearing does it).
- **Deleting a participation** now runs `TournamentEntry#release_results` (a `before_destroy` that
  replaces `dependent: :nullify`): it deletes the participation's byes and detaches every other
  result with its round cleared, in the destroy's own transaction.

## Bye

- `DeckResult::RESULTS` gains `"bye"`. The four results that are a game played stay a constant of
  their own, `DeckResult::GAME_RESULTS = %w[win loss draw timeout]`, and `RESULTS = GAME_RESULTS +
  %w[bye]`.
- **A bye exists only inside a participation**: the model refuses `result: "bye"` without a
  `tournament_entry` (owner's decision), backed by a second `CHECK`,
  `deck_results_bye_within_participation` = `result <> 'bye' OR tournament_entry_id IS NOT NULL`
  (`result` is nullable; a NULL result is refused by the model's presence validation, and `NULL <>
  'bye'` is NULL, which a `CHECK` accepts).
- **A bye carries no opponent, no score and no format question**: the model drops `archetype_id`
  and `score` and stores `match_format` `"bo1"` on a bye (`before_validation`), rather than refusing
  them. That callback runs **before** `derive_result_from_score`, which would otherwise read a
  leftover BO3 score and turn the bye into the win it spells (found by the plan review: the edit
  form posts its hidden score input whatever the result). The forms hide those fields when Bye is picked, but hidden fields still post — the edit
  form's archetype select keeps whatever was chosen before — and refusing would answer the click
  with an error about a field the reader can no longer see.
- **Detaching a bye is refused** with an alert naming the reason; the entry page shows a *Delete*
  button on a bye's row instead of *Detach*.
- **A bye is not a game played, so it is excluded from every matchup and win-rate figure.** The
  exclusion lives in two places and every reader goes through one of them:
  - `Deck#result_counts` keys its hash on `GAME_RESULTS`, so a bye is never counted, and every
    total a page prints is the sum of those counts, never `results.size`. The readers that used the
    result list's size as a denominator — `Decks::StatsView#overall_stats` and
    `Decks::VersionSummaryTable#win_rate` — now sum the counts.
  - `Deck#archetype_breakdown` skips byes: a bye has no archetype, so it would otherwise open an
    "Unknown" row of zeros on the stats and matchups pages.
  - `DeckVersionsController#index` counts `GAME_RESULTS`, so the history's `W / L / D / T` column
    keeps four figures; `Api::DeckResultsController`'s `deck_stats` already counts each game value
    by name.
  - `Decks::VersionPeriods` still dates a version's period from a bye (it was a round played with
    that list) but leaves it out of the count printed as "N matches".
  - `DeckResult.games` (`where.not(result: "bye")`) and `DeckResult#bye?` are the SQL and Ruby
    spellings #274 and any later reader use.
- Byes are listed (results page, entry page) with a neutral badge labelled "Bye", the match column
  reading "—". They appear in no statistics page at all, not even as a figure of their own.

## Forms

`DeckResults::ResultFields` now carries the tournament select and the round beside the format,
result and score, because the Bye button and the round both depend on the select and the
`match-result` controller has to see all three. It takes `entries:` (the deck's participations,
ordered as the two pickers ordered them) and `next_rounds:`; each option carries
`data-next-round`, and on the edit form the result's own participation carries the result's own
round. The archetype fields the two forms render differently are passed as a block and wrapped in
a target the controller hides on a bye.

- The round field is shown only while a participation is selected, and filled with that option's
  next round when the selection changes.
- The Bye button is shown only while a participation is selected; clearing the selection while Bye
  is picked clears the result.
- Picking Bye hides the format buttons, the score and the opponent fields.
- After a save the API answers `next_round` for the result's participation, and the modal writes it
  onto that option: the modal is a dialog on the deck page and survives the save, so without it the
  next result logged would be pre-filled with the round just used and refused.

## API and MCP

`POST /api/decks/:deck_id/results` permits `round`, and answers `round`, `tournament_entry_id` and
`next_round` (nil without a participation) beside its existing keys; `result` may be `"bye"`.
**No MCP tool records or lists deck results** (`Mcp::ServerController::TOOLS`), so the ticket's MCP
clause is dropped by the owner's decision and no tool is created.

## Entry page

`Tournaments::Entries::ShowView#results_section` lists results by `round` (then `id`), with a Round
column. Only that section is touched: the header section is #272's.

## Out of scope

The Swiss projection itself (#274). Showing byes as a figure on the stats pages.

## Decisions the owner may reverse

1. **Next free round = highest + 1**, not the lowest unused number. They differ only on a
   participation with a gap: rounds 1 and 3 recorded, the next is prefilled 4 here, 2 under the
   other rule. On the Stuttgart case (rounds 1-3 recorded, bye in round 4) both give 4.
2. **A bye's archetype and score are dropped, not refused.** Refusing would make the API's 422 the
   answer to a hidden field.
3. **Deleting a participation deletes its byes** (the other results are detached, round cleared).
   The alternatives: refuse to delete a participation holding a bye (`restrict_with_error`, the
   user deletes the byes first), or keep the bye as a win (the fake this ticket removes). On
   Stuttgart: deleting the participation deletes its bye and leaves the three losses as plain
   results with no round.
4. **Detaching a bye is refused** and the entry page offers Delete for it instead. Alternative:
   detaching deletes it.
5. **Byes are shown in no statistics page**, not even as a separate "byes" figure.
6. **Two `CHECK` constraints** beyond the index the ticket asked for.
7. **A result attached later goes after the highest round**, even when it was played before the
   rounds already recorded (the owner's "next free rounds" rule, applied literally). Found by the
   reviews: detaching round 2 of 1-2-3 and re-attaching it makes it round 4, and the entry page
   lists it after round 3. The alternative is to renumber the whole participation in played order
   on every attach — which silently moves rounds a member typed by hand. On Stuttgart (three losses
   logged live in rounds 1-3, a bye logged live in round 4) nothing is attached in bulk, so both
   rules give the same rounds.
