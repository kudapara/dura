import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"

// "Lend from the piggy" (R3, N4, N6): a live preview of what the request
// says, with the same math as Loans::Schedule / Loan on the server:
//   interest   = round(principal x rate), flat, half up
//   instalment = floor(total / months); the last one takes the remainder
//   annual     = rate x 12 / months (L-3), warned above 60%, never blocked
// Dura suggests no rate (L-5): an empty rate is 0%.
export default class extends Controller {
  static targets = [ "kind", "amount", "months", "rate", "destination",
                     "lent", "paid", "rateOut", "instalment", "total", "warning" ]
  static values = { annualWarning: Number }

  connect() { this.update() }

  update() {
    const joint = this.kindTargets.some(k => k.checked && k.value === "joint")
    this.destinationTarget.hidden = !joint

    const principal = parse(this.amountTarget.value)
    const months = parseInt(this.monthsTarget.value, 10)
    const bps = this.rateBps()
    const okMonths = months >= 1 && months <= 60

    this.lentTarget.textContent = principal > 0 ? format(principal) : "–"
    this.paidTarget.textContent = principal > 0 ? format(principal) : "–"

    if (bps === null) {
      this.rateOutTarget.textContent = "Type a rate like 10 or 2.5"
    } else if (okMonths) {
      this.rateOutTarget.textContent = `${this.pct(bps)} (about ${this.pct(this.annual(bps, months))} a year)`
    } else {
      this.rateOutTarget.textContent = this.pct(bps)
    }

    if (principal > 0 && okMonths && bps !== null && bps <= 10000) {
      const total = principal + Math.floor((principal * bps + 5000) / 10000)
      const base = Math.floor(total / months), last = total - base * (months - 1)
      this.instalmentTarget.textContent = months === 1 ? `One payment of ${format(total)}`
        : base === last ? `${months} × ${format(base)} a month`
        : `${months - 1} × ${format(base)}, then ${format(last)}`
      this.totalTarget.textContent = format(total)
    } else {
      this.instalmentTarget.textContent = "–"
      this.totalTarget.textContent = "–"
    }

    const annual = bps !== null && okMonths ? this.annual(bps, months) : 0
    this.warningTarget.hidden = !(annual > this.annualWarningValue)
    this.warningTarget.textContent = this.warningTarget.hidden ? ""
      : `That's about ${this.pct(annual)} a year, more than most lenders charge. You can still go ahead: it's your household's choice.`
  }

  // "10", "2.5", "12.75%" => basis points; "" => 0; unreadable => null.
  rateBps() {
    const raw = this.hasRateTarget ? this.rateTarget.value.trim().replace(/%$/, "").trim() : ""
    if (raw === "") return 0
    if (!/^\d+(\.\d{1,2})?$/.test(raw)) return null
    return Math.round(parseFloat(raw) * 100)
  }

  // Integer half-up rounding, like BigDecimal#round(half: :up) on the server.
  annual(bps, months) { return Math.floor((24 * bps + months) / (2 * months)) }

  pct(bps) { return `${parseFloat((bps / 100).toFixed(2))}%` }
}
