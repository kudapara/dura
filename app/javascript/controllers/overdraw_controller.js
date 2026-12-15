import { Controller } from "@hotwired/stimulus"
import { parse, format as formatIn, toInput } from "lib/money"

// Pay a bill: warns, as you type, when the amount is more than the envelope
// holds (audit BILL-1). The button then reads "Pay anyway" and the form says
// so (overdraw=1); the server asks again if a payment that overspends arrives
// without it. Nothing is blocked: overspending is the household's call.
export default class extends Controller {
  static targets = [ "amount", "warning", "message", "submit", "confirm", "partial" ]
  static values = { balance: Number, envelope: String, symbol: String }

  // The envelope's currency symbol (multi-currency); the household's when unset.
  fmt(cents) { return formatIn(cents, this.symbolValue || undefined) }

  connect() { this.check() }

  check() {
    const cents = parse(this.amountTarget.value)
    const over = cents > this.balanceValue
    this.warningTarget.hidden = !over
    this.confirmTarget.value = over ? "1" : "0"
    this.submitTarget.textContent = over ? "Pay anyway" : "Pay it"
    this.amountTarget.setAttribute("aria-invalid", String(over))
    if (over) {
      const short = cents - Math.max(this.balanceValue, 0)
      this.messageTarget.textContent = this.balanceValue > 0
        ? `${this.envelopeValue} only holds ${this.fmt(this.balanceValue)}. This is ${this.fmt(short)} more.`
        : `${this.envelopeValue} is empty. This overspends it by ${this.fmt(short)}.`
    }
  }

  payBalance() {
    this.amountTarget.value = toInput(this.balanceValue)
    this.check()
    this.amountTarget.focus()
  }
}
