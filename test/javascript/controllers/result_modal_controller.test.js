import { describe, expect, test } from "vitest"
import MatchResultController from "controllers/match_result_controller"
import ResultModalController from "controllers/result_modal_controller"
import { jsonResponse, mount, requests, settle, stubFetch } from "../support"
import { resultFields } from "./result_fields_fixture.js"

const controllers = { "result-modal": ResultModalController, "match-result": MatchResultController }

// Decks::ResultModal inside the deck page's controller element, reduced to the targets the
// controller reads; the result fields are DeckResults::ResultFields'.
const modal = `
  <div data-controller="result-modal" data-result-modal-deck-key-value="deck-key">
    <dialog data-result-modal-target="dialog">
      <input type="hidden" data-result-modal-target="archetypeId">
      ${resultFields()}
      <input type="text" data-result-modal-target="archetypeInput">
      <div data-result-modal-target="archetypeResults"></div>
      <div style="display: none;" data-result-modal-target="createSection">
        <input type="hidden" data-result-modal-target="primaryId">
        <input type="text" data-result-modal-target="primaryInput">
        <div data-result-modal-target="primaryResults"></div>
        <input type="hidden" data-result-modal-target="secondaryId">
        <input type="text" data-result-modal-target="secondaryInput">
        <div data-result-modal-target="secondaryResults"></div>
      </div>
      <textarea data-result-modal-target="notesInput"></textarea>
      <div data-result-modal-target="actions">
        <button data-action="result-modal#submit" data-result-modal-target="submitButton">Save</button>
      </div>
      <div hidden data-result-modal-target="versionPrompt">
        <p data-result-modal-target="versionPromptText"></p>
        <button data-version-choice="new" data-result-modal-target="versionChoice"></button>
        <button data-version-choice="current" data-result-modal-target="versionChoice"></button>
      </div>
    </dialog>
  </div>`

const saved = (body) => jsonResponse({
  id: 1, archetype: null, notes: "", created_at: "2026-05-01T10:00:00Z",
  deck_version: { number: 1, id: 1 }, deck_stats: { wins: 1, losses: 0, draws: 0, timeouts: 0 }, ...body
}, { status: 201 })

function choose(element, value) {
  const select = element.querySelector("select[name='deck_result[tournament_entry_id]']")
  select.value = value
  select.dispatchEvent(new Event("change", { bubbles: true }))
}

const option = (element) => element.querySelector("option[value='7']")

describe("result_modal_controller", () => {
  test("sends the participation and its round, and offers the answer's next round afterwards", async () => {
    stubFetch(saved({ result: "bye", tournament_entry_id: 7, round: 3, next_round: 4 }))
    const { element } = await mount(modal, controllers)
    element.querySelector("dialog").showModal()
    choose(element, "7")
    element.querySelector("[data-result=bye]").click()

    element.querySelector("[data-result-modal-target=submitButton]").click()
    await settle()

    expect(requests()).toMatchObject([ {
      url: "/api/decks/deck-key/results",
      method: "POST",
      body: { deck_result: { result: "bye", tournament_entry_id: "7", round: "3" } }
    } ])
    expect(option(element).dataset.nextRound).toBe("4")
    // The modal closed and reset; the next result logged there is offered the round after.
    expect(element.querySelector("dialog").open).toBe(false)
    expect(element.querySelector("select").value).toBe("")
    choose(element, "7")
    expect(element.querySelector("[name='deck_result[round]']").value).toBe("4")
  })

  test("sends neither a participation nor a round when none is selected", async () => {
    stubFetch(saved({ result: "win", tournament_entry_id: null, round: null, next_round: null }))
    const { element } = await mount(modal, controllers)
    element.querySelector("dialog").showModal()
    element.querySelector("[data-result=win]").click()

    element.querySelector("[data-result-modal-target=submitButton]").click()
    await settle()

    expect(requests()[0].body.deck_result).toMatchObject({ result: "win", tournament_entry_id: null, round: null })
    expect(option(element).dataset.nextRound).toBe("3")
  })

  // The round field is hidden, not emptied, when the participation goes back to None: whatever it
  // still holds must not be sent.
  test("a round left in the hidden field is not sent without a participation", async () => {
    stubFetch(saved({ result: "win", tournament_entry_id: null, round: null, next_round: null }))
    const { element } = await mount(modal, controllers)
    element.querySelector("dialog").showModal()
    choose(element, "7")
    choose(element, "")
    element.querySelector("[name='deck_result[round]']").value = "3"
    element.querySelector("[data-result=win]").click()

    element.querySelector("[data-result-modal-target=submitButton]").click()
    await settle()

    expect(requests()[0].body.deck_result).toMatchObject({ tournament_entry_id: null, round: null })
  })

  // A bye has no opponent: an archetype being created in the open section is not created for it.
  test("a bye creates no archetype, even with the new-archetype section open", async () => {
    stubFetch(saved({ result: "bye", tournament_entry_id: 7, round: 3, next_round: 4 }))
    const { element } = await mount(modal, controllers)
    element.querySelector("dialog").showModal()
    element.querySelector("[data-result-modal-target=createSection]").style.display = "block"
    element.querySelector("[data-result-modal-target=primaryId]").value = "5"
    choose(element, "7")
    element.querySelector("[data-result=bye]").click()

    element.querySelector("[data-result-modal-target=submitButton]").click()
    await settle()

    expect(requests().map((request) => request.url)).toEqual([ "/api/decks/deck-key/results" ])
  })
})
