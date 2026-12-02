// DeckResults::ResultFields as the deck page's modal renders it with one participation, whose
// next free round is 3. `opponent` stands for the block each form passes. `shown` is whether the
// markup shows the round and Bye, which the server derives from the same selection — a test that
// needs the controller to decide passes the opposite.
export function resultFields({ result = "", entry = "", round = "", format = "bo1", shown = Boolean(entry) } = {}) {
  const selected = (value) => (value === entry ? " selected" : "")
  const games = [ 0, 1, 2 ].map((i) => `
    <div class="match-score-row" data-match-result-target="gameRow">
      ${[ "W", "L", "T", "D" ].map((g) => `<button type="button" data-game="${g}" data-game-index="${i}"
        data-action="match-result#selectGame" data-match-result-target="gameBtn">${g}</button>`).join("")}
    </div>`).join("")

  return `
    <div class="result-fields" data-controller="match-result">
      <input type="hidden" name="deck_result[match_format]" value="${format}" data-match-result-target="matchFormatInput">
      <input type="hidden" name="deck_result[result]" value="${result}" data-match-result-target="resultInput">
      <input type="hidden" name="deck_result[score]" value="" data-match-result-target="scoreInput">
      <div class="form-group">
        <select name="deck_result[tournament_entry_id]" data-match-result-target="entrySelect"
                data-action="change->match-result#selectEntry">
          <option value=""${selected("")}>— None —</option>
          <option value="7" data-next-round="3"${selected("7")}>Quiet Open (May 1, 2026)</option>
        </select>
      </div>
      <div class="form-group" data-match-result-target="roundGroup"${shown ? "" : " hidden"}>
        <input type="number" min="1" name="deck_result[round]" value="${round}" data-match-result-target="roundInput">
      </div>
      <div class="form-group" data-match-result-target="byeHidden">
        <button type="button" data-format="bo1" data-action="match-result#selectFormat" data-match-result-target="formatBtn">BO1</button>
        <button type="button" data-format="bo3" data-action="match-result#selectFormat" data-match-result-target="formatBtn">BO3</button>
      </div>
      <div data-match-result-target="resultButtons">
        ${[ "win", "loss", "draw", "timeout" ].map((r) => `<button type="button" data-result="${r}"
          data-action="match-result#selectResult" data-match-result-target="resultBtn">${r}</button>`).join("")}
        <button type="button" data-result="bye" data-action="match-result#selectResult"
                data-match-result-target="resultBtn byeButton"${shown ? "" : " hidden"}>Bye</button>
      </div>
      <div class="match-score-section" data-match-result-target="scoreSection byeHidden" style="display: none;">${games}</div>
      <div data-match-result-target="byeHidden"><input type="text" name="opponent"></div>
    </div>`
}
