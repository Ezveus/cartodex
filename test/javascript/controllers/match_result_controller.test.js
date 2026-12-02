import { describe, expect, test } from "vitest"
import MatchResultController from "controllers/match_result_controller"
import { mount } from "../support"
import { resultFields } from "./result_fields_fixture.js"

const controllers = { "match-result": MatchResultController }

const $ = (element, selector) => element.querySelector(selector)
const bye = (element) => $(element, "[data-result=bye]")
const byeHidden = (element) => Array.from(element.querySelectorAll("[data-match-result-target~=byeHidden]"))

function choose(element, value) {
  const select = $(element, "select")
  select.value = value
  select.dispatchEvent(new Event("change", { bubbles: true }))
}

describe("match_result_controller", () => {
  // Decided from the select on connect rather than trusted from the markup: a browser restoring
  // form state on Back can bring the select back with a value the markup did not render.
  test("offers no Bye and no round while no participation is selected", async () => {
    const { element } = await mount(resultFields({ shown: true }), controllers)

    expect(bye(element).hidden).toBe(true)
    expect($(element, "[data-match-result-target=roundGroup]").hidden).toBe(true)
  })

  test("selecting a participation shows Bye and the round, filled with that participation's next round", async () => {
    const { element } = await mount(resultFields(), controllers)

    choose(element, "7")

    expect(bye(element).hidden).toBe(false)
    expect($(element, "[data-match-result-target=roundGroup]").hidden).toBe(false)
    expect($(element, "[name='deck_result[round]']").value).toBe("3")
  })

  test("clearing the participation while Bye is picked clears the result, the round and the Bye", async () => {
    const { element } = await mount(resultFields(), controllers)
    choose(element, "7")
    bye(element).click()
    expect($(element, "[name='deck_result[result]']").value).toBe("bye")

    choose(element, "")

    expect($(element, "[name='deck_result[result]']").value).toBe("")
    expect($(element, "[name='deck_result[round]']").value).toBe("")
    expect(bye(element).hidden).toBe(true)
    expect(byeHidden(element).some((el) => el.hidden)).toBe(false)
  })

  test("clearing the participation keeps a game result", async () => {
    const { element } = await mount(resultFields(), controllers)
    choose(element, "7")
    $(element, "[data-result=win]").click()

    choose(element, "")

    expect($(element, "[name='deck_result[result]']").value).toBe("win")
  })

  test("picking Bye hides the format, the score and the opponent; a game result shows them again", async () => {
    const { element } = await mount(resultFields(), controllers)
    choose(element, "7")
    $(element, "[data-format=bo3]").click()

    bye(element).click()

    expect(byeHidden(element).map((el) => el.hidden)).toEqual([ true, true, true ])

    $(element, "[data-result=win]").click()

    expect(byeHidden(element).map((el) => el.hidden)).toEqual([ false, false, false ])
    expect($(element, ".match-score-section").style.display).toBe("")
  })

  // The edit form of a bye: its participation is selected and its round filled before any change.
  test("a bye already recorded keeps its round and hides the bye-hidden fields on connect", async () => {
    const { element } = await mount(resultFields({ result: "bye", entry: "7", round: "2" }), controllers)

    expect(bye(element).hidden).toBe(false)
    expect($(element, "[name='deck_result[round]']").value).toBe("2")
    expect(byeHidden(element).every((el) => el.hidden)).toBe(true)
  })

  test("a participation selected on connect shows Bye and the round", async () => {
    const { element } = await mount(resultFields({ entry: "7", round: "1", shown: false }), controllers)

    expect(bye(element).hidden).toBe(false)
    expect($(element, "[data-match-result-target=roundGroup]").hidden).toBe(false)
    expect($(element, "[name='deck_result[round]']").value).toBe("1")
  })

  test("reset clears the participation and the round", async () => {
    const { element, controller } = await mount(resultFields(), controllers)
    choose(element, "7")

    controller("match-result").reset()

    expect($(element, "select").value).toBe("")
    expect($(element, "[name='deck_result[round]']").value).toBe("")
    expect($(element, "[data-match-result-target=roundGroup]").hidden).toBe(true)
    expect(bye(element).hidden).toBe(true)
  })
})
