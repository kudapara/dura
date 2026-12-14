import { Controller } from "@hotwired/stimulus"
import { parse, format as formatIn, toInput } from "lib/money"
import { sfx } from "controllers/sound_controller"
import { refuse } from "lib/interactions"

// Cash in (prototype cashInSheet): live exchange cost, "every note has a home",
// Fill to budget, Rest to piggy. "Left to place" must reach zero; pressing
// the button before then says so instead of doing nothing.
// "Repay piggy" rows (piggy loans, N3) are splits too: they come first in
// the form, so Fill to budget covers them first; x removes one for this time.
export default class extends Controller {
  static targets = [ "electronic", "cash", "fx", "split", "left", "leftBox", "leftFig", "payday", "submit" ]
  // symbol: the cash's currency (multi-currency); cross: the money arrived in
  // another currency, so there is a rate instead of an exchange cost.
  // code: the cash's currency code, to tell when the money arrived in another.
  static values = { symbol: String, cross: Boolean, code: String }

  connect() { this.update() }

  cash() { return parse(this.cashTarget.value || (this.crossValue ? "" : this.electronicTarget.value)) }

  update() {
    const el = parse(this.electronicTarget.value), ca = this.cash(), loss = el - ca
    const format = (cents) => formatIn(cents, this.symbolValue || undefined)
    this.fxTarget.textContent = this.crossValue ? "" : el > 0 && ca > 0
      ? (loss > 0 ? `Exchange cost ${format(loss)} (${(loss / el * 100).toFixed(1)}%)` : loss < 0 ? `You got ${format(-loss)} extra in cash` : "Straight swap, no exchange cost")
      : ""
    const allocated = this.splitTargets.reduce((sum, i) => sum + parse(i.value), 0)
    const left = ca - allocated
    this.leftTarget.textContent = ca > 0 ? (left > 0 ? `${format(left)} still to put in an envelope` : left < 0 ? `That's ${format(-left)} more than you have` : "Every note has a home") : "Enter the cash you have first"
    this.leftTarget.dataset.tone = left < 0 ? "neg" : left > 0 && ca > 0 ? "warn" : left === 0 && ca > 0 ? "pos" : ""
    this.leftFigTarget.textContent = format(ca > 0 ? left : 0)
    this.leftBoxTarget.dataset.tone = ca > 0 ? this.leftTarget.dataset.tone : "idle"
    this.ready = ca > 0 && left === 0
  }

  // "It arrived in" changed: the electronic field's prefix follows, and a
  // cross-currency arrival has a rate instead of an exchange cost.
  arrived(event) {
    const option = event.currentTarget.selectedOptions[0]
    this.crossValue = !!this.codeValue && event.currentTarget.value !== this.codeValue
    const prefix = this.electronicTarget.closest(".money-field")?.querySelector(".cur")
    if (prefix && option?.dataset.symbol) prefix.textContent = option.dataset.symbol
    this.update()
  }

  check(event) {
    this.update()
    if (this.ready) return
    event.preventDefault()
    refuse(this.leftTarget)
    this.leftTarget.setAttribute("role", "alert")
    ;(this.cash() > 0 ? this.splitTargets.find(i => !i.closest("[hidden]")) : this.cashTarget)?.focus()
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
    this.update(); sfx("tap")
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

  // Payday plan: ask the server for the suggested split (bills due before the
  // next payday, then budget shortfalls, rest to the piggy) and fill the
  // envelope inputs. It only suggests: nothing is recorded until the form is
  // submitted.
  async payday(event) {
    event.preventDefault()
    const cash = this.cash()
    if (!(cash > 0)) { this.paydayTarget.textContent = "Enter the cash you have first."; return }
    const url = new URL(event.currentTarget.dataset.paydayUrl, window.location.origin)
    url.searchParams.set("cash", (cash / 100).toFixed(2))
    const data = await (await fetch(url, { headers: { Accept: "application/json" } })).json()
    if (!data.lines) { this.paydayTarget.textContent = data.error || "No plan yet."; return }
    const byEnvelope = new Map(data.lines.map(l => [ String(l.envelope_id), l.amount_cents ]))
    this.splitTargets.forEach(input => {
      const id = input.dataset.envelope
      if (!id) return
      input.value = toInput(byEnvelope.get(String(id)) || 0)
    })
    this.paydayTarget.textContent = `Suggested for payday ${data.payday_on}: ` +
      (data.lines.length ? data.lines.map(l => `${l.name} ${formatIn(l.amount_cents, this.symbolValue || undefined)}`).join(", ") : "nothing to plan")
    this.update(); sfx("tap")
  }

  rest(event) {
    event.preventDefault()
    const pig = this.splitTargets.find(i => i.dataset.piggy === "true")
    if (!pig) return
    const others = this.splitTargets.filter(i => i !== pig).reduce((s, i) => s + parse(i.value), 0)
    pig.value = toInput(Math.max(0, this.cash() - others))
    this.update(); sfx("tap")
  }
}
