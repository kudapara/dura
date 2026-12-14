import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"
import { refuse } from "lib/interactions"

// The move sheet: the button says what moves where, the line under the
// target says what both envelopes hold afterwards, and taking the source
// below zero is called out first.
export default class extends Controller {
  static targets = [ "amount", "to", "after", "warn", "warnText", "submit" ]
  static values = { fromName: String, fromBalance: Number }

  connect() { this.update() }

  update() {
    const cents = parse(this.amountTarget.value)
    const option = this.toTarget.selectedOptions[0]
    const toName = option?.dataset.name || ""
    const toBalance = Number(option?.dataset.balance || 0)
    const left = this.fromBalanceValue - cents
    const short = cents > 0 && left < 0
    this.submitTarget.textContent = cents > 0 ? `Move ${format(cents)} to ${toName}${short ? " anyway" : ""}` : "Move cash"
    this.afterTarget.textContent = cents > 0 ? `After: ${this.fromNameValue} ${format(left)} · ${toName} ${format(toBalance + cents)}` : ""
    this.warnTarget.hidden = !short
    if (short) this.warnTextTarget.textContent = `${this.fromNameValue} only holds ${format(this.fromBalanceValue)}. Moving ${format(cents)} takes it to ${format(left)}.`
  }

  check(event) {
    if (parse(this.amountTarget.value) > 0) return
    event.preventDefault()
    const input = this.amountTarget
    refuse(input.closest(".money-field") || input)
    input.setAttribute("aria-invalid", "true")
    let error = document.getElementById(`${input.id}_error`)
    if (!error) {
      error = Object.assign(document.createElement("p"), { id: `${input.id}_error`, className: "field-err" })
      error.setAttribute("role", "alert")
      input.closest(".money-field").after(error)
      input.setAttribute("aria-describedby", error.id)
    }
    error.textContent = "Enter how much to move."
    input.focus()
  }
}
