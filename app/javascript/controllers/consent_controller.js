import { Controller } from "@hotwired/stimulus"

// Consent boxes (Legal 5.1, 5.2): the button stays disabled until its box is
// ticked, with a hint under it saying so. The server refuses an unticked
// submit too.
export default class extends Controller {
  static targets = ["box", "submit", "hint"]

  connect() { this.toggle() }

  toggle() {
    const ticked = this.boxTarget.checked
    this.submitTarget.disabled = !ticked
    if (this.hasHintTarget) this.hintTarget.hidden = ticked
  }
}
