import { Controller } from "@hotwired/stimulus"

// A destructive button that unlocks only when the typed text matches exactly
// (Settings > Danger zone: "Type Demo family to confirm"). The server checks
// the name again; this only stops a tap before the person has read it.
export default class extends Controller {
  static targets = [ "input", "submit", "hint" ]
  static values = { expected: String }

  connect() { this.check() }

  check() {
    const typed = this.inputTarget.value.trim()
    const ok = typed === this.expectedValue
    this.submitTarget.disabled = !ok
    this.element.toggleAttribute("data-matched", ok)
    if (this.hasHintTarget) {
      this.hintTarget.textContent = ok
        ? "Name matches. This can't be undone."
        : typed && this.expectedValue.toLowerCase().startsWith(typed.toLowerCase())
          ? "Keep typing. It has to match exactly, capitals included."
          : "The button unlocks when the name matches exactly."
    }
  }
}
