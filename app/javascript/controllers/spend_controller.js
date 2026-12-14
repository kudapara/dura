import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"
import { sfx } from "controllers/sound_controller"
import { refuse } from "lib/interactions"

// The spend sheet (spends/new): the button says the amount, a line under the
// amount says what the envelope is left with, and a spend that takes an
// envelope below zero is called out before it is recorded.
export default class extends Controller {
  static targets = [ "amount", "chips", "cash", "after", "warn", "warnText", "iou", "submit" ]

  connect() {
    this.update()
    this.reveal(false)
  }

  pick() {
    sfx("tap")
    this.reveal(true)
    this.update()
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
    const cents = parse(this.amountTarget.value)
    const chosen = this.chosen
    if (!chosen) return
    const name = chosen.dataset.name
    const cash = this.cashEnvelope
    const after = cash.balance - cents
    const budget = Number(chosen.dataset.budget || 0)
    const budgetLeft = budget - Number(chosen.dataset.spent || 0)
    const short = cents > 0 && after < 0

    this.submitTarget.textContent = cents > 0 ? `Record ${format(cents)}${short ? " anyway" : ""}` : "Record spend"

    // What the envelope is left with
    let line = cents > 0 ? `Leaves ${format(after)} in ${cash.name}` : `${format(cash.balance)} in ${cash.name}`
    let tone = ""
    if (budget > 0) {
      const left = budgetLeft - cents
      if (left < 0 && cents > 0) { line += ` · ${format(-left)} over budget`; tone = "warn" }
      else line += ` · ${format(Math.max(left, 0))} of ${format(budget)} budget left`
    }
    this.afterTarget.textContent = line
    this.afterTarget.dataset.tone = tone

    // Overdraw: say so before it happens
    this.warnTarget.hidden = !short
    if (short) this.warnTextTarget.textContent = `${cash.name} only holds ${format(cash.balance)}. Record it anyway and the envelope shows ${format(after)} until you cash in or move cash there, or pick another envelope.`

    // Paid with another envelope's cash: an IOU
    if (this.hasIouTarget) {
      this.iouTarget.textContent = cash.same ? "" : `${cash.name} lends ${name} ${format(cents)}. Pay it back from ${name} when you can.`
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
