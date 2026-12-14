import { Controller } from "@hotwired/stimulus"

// Show or hide a password. The button is hidden without JavaScript, and the
// field goes back to dots before the form is sent, so a password manager or
// the browser's back cache never keeps it as plain text.
export default class extends Controller {
  static targets = [ "input", "button" ]

  connect() {
    this.buttonTarget.hidden = false
    this.hide = this.hide.bind(this)
    this.inputTarget.form?.addEventListener("submit", this.hide)
  }

  disconnect() { this.inputTarget.form?.removeEventListener("submit", this.hide) }

  toggle() {
    const show = this.inputTarget.type === "password"
    this.inputTarget.type = show ? "text" : "password"
    this.buttonTarget.setAttribute("aria-pressed", String(show))
    this.buttonTarget.setAttribute("aria-label", show ? "Hide password" : "Show password")
    this.inputTarget.focus({ preventScroll: true })
  }

  hide() {
    this.inputTarget.type = "password"
    this.buttonTarget.setAttribute("aria-pressed", "false")
    this.buttonTarget.setAttribute("aria-label", "Show password")
  }
}
