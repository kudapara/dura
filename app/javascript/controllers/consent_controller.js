import { Controller } from "@hotwired/stimulus"

// Consent boxes (Legal 5.1, 5.2): the button stays disabled until its box is
// ticked (all of them, when there are several), with a hint under it saying so. The server refuses an unticked
// submit too.
export default class extends Controller {
  static targets = ["box", "submit", "hint"]

  connect() { this.toggle() }

  toggle() {
    // Every required box (a form may have more than one, e.g. T-4 and the
    // group consent when a keeper creates a mukando group).
    const ticked = this.boxTargets.every((box) => box.checked)
    this.submitTarget.disabled = !ticked
    if (this.hasHintTarget) this.hintTarget.hidden = ticked
  }
}
