import { Controller } from "@hotwired/stimulus"

// Consent boxes (Legal 5.1, 5.2): the button stays disabled until its box is
// ticked. The server refuses an unticked submit too.
export default class extends Controller {
  static targets = ["box", "submit"]

  connect() { this.toggle() }

  toggle() {
    this.submitTarget.disabled = !this.boxTarget.checked
  }
}
