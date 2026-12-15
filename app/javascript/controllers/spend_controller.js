import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"
import { sfx } from "controllers/sound_controller"
import { refuse } from "lib/interactions"

// The spend sheet (spends/new): the button says the amount, a line under the
// amount says what the envelope is left with, and a spend that takes an
// envelope below zero is called out before it is recorded.
//
// Multi-currency (D6, F1): every figure is in the chosen envelope's currency;
// "Paid with cash from" offers only envelopes in that currency, and "Paid
// with other notes" only envelopes in another one, each carrying the
// remembered rate for its pair (rates: { "USD>ZWG": { num, den, last } }) for
// the exchange controller that sits inside it.
export default class extends Controller {
  static targets = [ "amount", "chips", "cash", "after", "warn", "warnText", "iou", "submit",
    "change", "changeAmounts", "currencyName" ]
  static values = { rates: Object }

  connect() {
    this.syncCurrency()
    this.update()
    this.reveal(false)
  }

  pick() {
    sfx("tap")
    this.reveal(true)
    this.syncCurrency()
    this.update()
  }

  get symbol() { return this.chosen?.dataset.symbol || undefined }

  // The chosen envelope's currency: the amount's prefix, which cash can pay
  // for it, which notes would need changing first.
  syncCurrency() {
    const chosen = this.chosen
    if (!chosen) return
    const code = chosen.dataset.currency
    const symbol = this.symbol
    const prefix = this.amountTarget.closest(".money-field")?.querySelector(".cur")
    if (prefix && symbol) prefix.textContent = symbol
    if (this.hasCashTarget) {
      for (const option of this.cashTarget.options) {
        if (!option.value) continue
        const other = option.dataset.currency && option.dataset.currency !== code
        option.hidden = option.disabled = other
        if (other && option.selected) this.cashTarget.value = ""
      }
    }
    if (!this.hasChangeTarget) return
    for (const option of this.changeTarget.options) {
      if (!option.value) continue
      const same = option.dataset.currency === code
      option.hidden = option.disabled = same
      if (same && option.selected) this.changeTarget.value = ""
      const rate = this.ratesValue[`${option.dataset.currency}>${code}`]
      option.dataset.toSymbol = symbol || ""
      option.dataset.num = rate?.num ?? ""
      option.dataset.den = rate?.den ?? ""
      option.dataset.last = rate?.last ?? ""
    }
    if (this.hasCurrencyNameTarget) this.currencyNameTarget.textContent = chosen.dataset.currencyName || code
    const worth = document.getElementById("spend_change_worth")?.closest(".money-field")?.querySelector(".cur")
    if (worth && symbol) worth.textContent = symbol
    this.changeFrom()
  }

  // Notes from another envelope: show the two amounts in their currencies,
  // and let the exchange controller suggest "Worth" at the remembered rate.
  changeFrom() {
    if (!this.hasChangeTarget) return
    const option = this.changeTarget.selectedOptions[0]
    const on = !!this.changeTarget.value
    if (this.hasChangeAmountsTarget) this.changeAmountsTarget.hidden = !on
    const handed = document.getElementById("spend_change_handed")?.closest(".money-field")?.querySelector(".cur")
    if (handed && option?.dataset.fromSymbol) handed.textContent = option.dataset.fromSymbol
    this.changeTarget.dispatchEvent(new CustomEvent("spend:currency"))
  }

  get chosen() { return this.chipsTarget.querySelector("input:checked") }

  // The envelope the cash physically leaves: the chosen one, or another one
  // picked under More ("Paid with cash from").
  get cashEnvelope() {
    const chosen = this.chosen
    const id = this.hasCashTarget ? this.cashTarget.value : ""
    if (!id || id === chosen?.value) return { name: chosen?.dataset.name, balance: Number(chosen?.dataset.balance || 0), same: true }
    const option = this.cashTarget.selectedOptions[0]
    return { name: option.dataset.name, balance: Number(option.dataset.balance || 0), same: false }
  }

  update() {
    const fmt = (c) => format(c, this.symbol)
    const cents = parse(this.amountTarget.value)
    const chosen = this.chosen
    if (!chosen) return
    const name = chosen.dataset.name
    const cash = this.cashEnvelope
    const after = cash.balance - cents
    const budget = Number(chosen.dataset.budget || 0)
    const budgetLeft = budget - Number(chosen.dataset.spent || 0)
    const short = cents > 0 && after < 0

    this.submitTarget.textContent = cents > 0 ? `Record ${fmt(cents)}${short ? " anyway" : ""}` : "Record spend"

    // What the envelope is left with
    let line = cents > 0 ? `Leaves ${fmt(after)} in ${cash.name}` : `${fmt(cash.balance)} in ${cash.name}`
    let tone = ""
    if (budget > 0) {
      const left = budgetLeft - cents
      if (left < 0 && cents > 0) { line += ` · ${fmt(-left)} over budget`; tone = "warn" }
      else line += ` · ${fmt(Math.max(left, 0))} of ${fmt(budget)} budget left`
    }
    this.afterTarget.textContent = line
    this.afterTarget.dataset.tone = tone

    // Overdraw: say so before it happens
    this.warnTarget.hidden = !short
    if (short) this.warnTextTarget.textContent = `${cash.name} only holds ${fmt(cash.balance)}. Record it anyway and the envelope shows ${fmt(after)} until you cash in or move cash there, or pick another envelope.`

    // Paid with another envelope's cash: an IOU
    if (this.hasIouTarget) {
      this.iouTarget.textContent = cash.same ? "" : `${cash.name} lends ${name} ${fmt(cents)}. Pay it back from ${name} when you can.`
    }
  }

  // Nothing typed: say what is missing instead of a dead button.
  check(event) {
    if (parse(this.amountTarget.value) > 0) return
    event.preventDefault()
    const input = this.amountTarget
    refuse(input.closest(".money-field") || input)
    input.setAttribute("aria-invalid", "true")
    let error = document.getElementById(`${input.id}_error`)
    if (!error) {
      error = document.createElement("p")
      error.id = `${input.id}_error`
      error.className = "field-err"
      error.setAttribute("role", "alert")
      input.closest(".money-field").after(error)
      input.setAttribute("aria-describedby", error.id)
    }
    error.textContent = "Enter how much you paid."
    input.focus()
  }

  // Keep the chosen chip in view in the scrolling row.
  reveal(smooth) {
    const label = this.chosen?.closest("label")
    if (!label) return
    const row = this.chipsTarget
    const left = label.offsetLeft - row.offsetLeft - 16
    row.scrollTo({ left: Math.max(left, 0), behavior: smooth ? "smooth" : "instant" })
  }
}
