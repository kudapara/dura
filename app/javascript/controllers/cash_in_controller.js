import { Controller } from "@hotwired/stimulus"
import { parse, format, toInput } from "lib/money"
import { sfx } from "controllers/sound_controller"

// Cash in (prototype cashInSheet): live exchange cost, "every note has a home",
// Fill to budget, Rest to piggy. Save stays disabled until splits == cash.
// "Repay piggy" rows (piggy loans, N3) are splits too: they come first in
// the form, so Fill to budget covers them first; x removes one for this time.
export default class extends Controller {
  static targets = [ "electronic", "cash", "fx", "split", "left", "submit" ]

  connect() { this.update() }

  cash() { return parse(this.cashTarget.value || this.electronicTarget.value) }

  update() {
    const el = parse(this.electronicTarget.value), ca = this.cash(), loss = el - ca
    this.fxTarget.textContent = el > 0 && ca > 0
      ? (loss > 0 ? `Exchange cost ${format(loss)} (${(loss / el * 100).toFixed(1)}%)` : loss < 0 ? `You got ${format(-loss)} extra in cash` : "Straight swap, no exchange cost")
      : ""
    const allocated = this.splitTargets.reduce((sum, i) => sum + parse(i.value), 0)
    const left = ca - allocated
    this.leftTarget.textContent = ca > 0 ? (left > 0 ? `${format(left)} still to put somewhere` : left < 0 ? `That's ${format(-left)} more than you have` : "Every note has a home") : ""
    this.leftTarget.className = "note" + (left < 0 ? " bad" : left > 0 ? " warn" : "")
    this.submitTarget.disabled = !(ca > 0 && left === 0)
  }

  fill(event) {
    event.preventDefault()
    let left = this.cash()
    this.splitTargets.forEach(input => {
      const need = Number(input.dataset.need || 0)
      const give = Math.min(need, Math.max(0, left))
      input.value = toInput(give)
      left -= give
    })
    this.update(); sfx("tick")
  }

  skipRepay(event) {
    event.preventDefault()
    const row = event.currentTarget.closest(".split")
    const input = row.querySelector("input")
    input.value = ""
    input.dataset.need = 0
    row.hidden = true
    this.update()
  }

  rest(event) {
    event.preventDefault()
    const pig = this.splitTargets.find(i => i.dataset.piggy === "true")
    if (!pig) return
    const others = this.splitTargets.filter(i => i !== pig).reduce((s, i) => s + parse(i.value), 0)
    pig.value = toInput(Math.max(0, this.cash() - others))
    this.update(); sfx("oink")
  }
}
