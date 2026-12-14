import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"

// Live "Pay $X" label, IOU preview and low-cash warning (prototype spendSheet).
export default class extends Controller {
  static targets = [ "amount", "cash", "preview", "submit" ]
  static values = { budgetId: String, budgetName: String, symbol: String }

  connect() { this.update() }

  // The budget envelope's currency symbol; the household's when unset.
  get symbol() { return this.hasSymbolValue && this.symbolValue ? this.symbolValue : undefined }

  update() {
    const cents = parse(this.amountTarget.value)
    const option = this.cashTarget.selectedOptions[0]
    const cashName = option?.dataset.name || ""
    const balance = Number(option?.dataset.balance || 0)
    this.submitTarget.textContent = `Pay ${format(cents, this.symbol)}`
    this.submitTarget.disabled = !(cents > 0)

    let message = ""
    if (this.cashTarget.value !== this.budgetIdValue) {
      message = `${cashName} will lend ${this.budgetNameValue} ${format(cents, this.symbol)}. Move it back when you get change.`
    }
    const short = cents > balance
    if (short) message += ` ${cashName} only holds ${format(balance, this.symbol)}, so this will show negative until you count again.`
    this.previewTarget.textContent = message.trim()
    this.previewTarget.className = "note" + (short ? " warn" : "")
  }
}
