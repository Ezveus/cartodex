import { expect, test } from "vitest"
import EntryFieldController from "controllers/entry_field_controller"
import { mount } from "../support"

// The fragment Tournaments::Entries::Form renders, reduced to what the controller reads.
function fragment({ selected = "", resolvedHidden = true, inputHidden = false } = {}) {
  const option = (value, label, summary) =>
    `<option value="${value}"${summary ? ` data-field-summary="${summary}"` : ""}${value === selected ? " selected" : ""}>${label}</option>`

  return `
    <div data-controller="entry-field">
      <select data-entry-field-target="profile" data-action="change->entry-field#toggle">
        ${option("", "— None —")}
        ${option("1", "Ash", "Junior field 6 (from the event) → 3 Swiss rounds, no top cut. CP paid down to 2nd.")}
        ${option("2", "Misty", "Senior field 8 (from the event) → 3 Swiss rounds, no top cut. CP paid down to 4th.")}
        ${option("3", "Brock")}
      </select>
      <div data-entry-field-target="resolved"${resolvedHidden ? " hidden" : ""}><p data-entry-field-target="summary"></p></div>
      <div data-entry-field-target="input"${inputHidden ? " hidden" : ""}><input name="tournament_entry[participant_count]" value="135"></div>
    </div>`
}

function choose(select, value) {
  select.value = value
  select.dispatchEvent(new Event("change"))
}

test("follows the profile select: the server's sentence for a resolving option, the input otherwise", async () => {
  const { element } = await mount(fragment(), { "entry-field": EntryFieldController })
  const select = element.querySelector("select")
  const resolved = element.querySelector("[data-entry-field-target=resolved]")
  const summary = element.querySelector("[data-entry-field-target=summary]")
  const input = element.querySelector("[data-entry-field-target=input]")

  choose(select, "1")
  expect(summary.textContent).toBe("Junior field 6 (from the event) → 3 Swiss rounds, no top cut. CP paid down to 2nd.")
  expect(resolved.hidden).toBe(false)
  expect(input.hidden).toBe(true)

  choose(select, "2")
  expect(summary.textContent).toBe("Senior field 8 (from the event) → 3 Swiss rounds, no top cut. CP paid down to 4th.")

  choose(select, "3")
  expect(summary.textContent).toBe("")
  expect(resolved.hidden).toBe(true)
  expect(input.hidden).toBe(false)

  choose(select, "")
  expect(resolved.hidden).toBe(true)
  expect(input.hidden).toBe(false)
  expect(input.querySelector("input").value).toBe("135")
})

test("applies the selected option on connect", async () => {
  const { element } = await mount(fragment({ selected: "2", resolvedHidden: true, inputHidden: false }), { "entry-field": EntryFieldController })

  expect(element.querySelector("[data-entry-field-target=summary]").textContent).toMatch(/^Senior field 8/)
  expect(element.querySelector("[data-entry-field-target=resolved]").hidden).toBe(false)
  expect(element.querySelector("[data-entry-field-target=input]").hidden).toBe(true)
})
