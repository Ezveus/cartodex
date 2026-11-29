import { Controller } from "@hotwired/stimulus"

// The participation form's field: shows the event's division size for the selected profile, or
// the participant-count input when the event cannot answer (#272). The server writes its whole
// sentence onto each profile <option> as data-field-summary, and only on an option that resolves;
// this controller copies the selected option's sentence across and computes nothing. The input
// is hidden rather than removed, so a stored fallback value survives a profile switch.
export default class extends Controller {
  static targets = ["profile", "resolved", "summary", "input"]

  connect() {
    this.toggle()
  }

  toggle() {
    const option = this.profileTarget.selectedOptions[0]
    const summary = option?.dataset.fieldSummary

    if (summary) this.summaryTarget.textContent = summary
    this.resolvedTarget.hidden = !summary
    this.inputTarget.hidden = Boolean(summary)
  }
}
