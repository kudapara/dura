import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"

// The investment payment sheet: adds the amount and every cost as you type,
// and says what leaves the envelope and what it holds afterwards.
export default class extends Controller {
  static targets = [ "amount", "envelope", "total", "submit" ]
  static values = { symbol: String }

  connect() { this.update() }

  fmt(cents) { return format(cents, this.symbolValue || undefined) }

  update() {
    const total = this.amountTargets.reduce((sum, input) => sum + parse(input.value), 0)
    const option = this.envelopeTarget.selectedOptions[0]
    const name = option?.dataset.name
    if (total <= 0) {
      this.totalTarget.textContent = ""
      this.submitTarget.textContent = "Record the payment"
      return
    }
    this.submitTarget.textContent = `Record ${this.fmt(total)}`
    this.totalTarget.textContent = name
      ? `${this.fmt(total)} leaves ${name}. It will hold ${this.fmt(Number(option.dataset.balance || 0) - total)}.`
      : `${this.fmt(total)} in all.`
  }
}
