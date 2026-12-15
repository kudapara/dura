import { Controller } from "@hotwired/stimulus"

// "Paying off debt": the extra slider and its exact amount stay in step, and
// any change re-asks the server for the plan (Debts::Plan does the sums; this
// never computes anything). Typing and sliding wait a moment so a drag sends
// one request, not fifty. Without JS, a <noscript> button sends it.
export default class extends Controller {
  static targets = ["form", "range", "amount"]

  disconnect() { clearTimeout(this.timer) }

  slide() {
    this.amountTarget.value = this.rangeTarget.value
    this.later()
  }

  type() {
    const units = parseFloat(this.amountTarget.value.replace(/[^\d.]/g, ""))
    if (!Number.isNaN(units)) this.rangeTarget.value = Math.min(units, Number(this.rangeTarget.max))
    this.later()
  }

  submitNow() {
    clearTimeout(this.timer)
    this.element.requestSubmit()
  }

  later() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.element.requestSubmit(), 300)
  }
}
