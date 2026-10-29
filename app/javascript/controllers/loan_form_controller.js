import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"

// "Lend from the piggy" (R3, N4, N6, N21): a live preview of what the request
// says, with the same math as Loans::Schedule / Loan on the server:
//   interest   = round(principal x rate), flat, half up
//   instalment = floor(total / months); the last one takes the remainder
//   APR        = the monthly rate that discounts the instalments back to the
//                amount paid out, x 12, whole percent (L-3, N21)
//   warning    = personal loans only, when the APR BEFORE rounding is above
//                5% a year (Legal P1-1..P1-3); never blocked
// Dura suggests no rate (L-5): an empty rate is 0%. An amount over the
// piggy's cash is flagged here and the button disabled; the server refuses
// it too (N5).
export default class extends Controller {
  static targets = [ "kind", "amount", "months", "rate", "destination", "interest", "over", "submit",
                     "lent", "paid", "paidRow", "rateOut", "instalment", "total", "warning" ]
  static values = { annualWarning: Number, cash: Number }

  connect() { this.update() }

  update() {
    const joint = this.kindTargets.some(k => k.checked && k.value === "joint")
    this.destinationTarget.hidden = !joint

    const principal = parse(this.amountTarget.value)
    const months = parseInt(this.monthsTarget.value, 10)
    const bps = this.rateBps()
    const okMonths = months >= 1 && months <= 60

    const over = principal > this.cashValue
    this.overTarget.hidden = !over
    this.overTarget.textContent = over ? `The piggy has ${format(this.cashValue)} in cash` : ""
    this.amountTarget.setAttribute("aria-invalid", over ? "true" : "false")
    this.submitTarget.disabled = over

    // Dura charges nothing, so the borrower gets the whole amount; the row
    // only shows if that ever differs (the loan page and exports always
    // show it, L-1).
    const paidOut = principal
    this.lentTarget.textContent = principal > 0 ? format(principal) : "–"
    this.paidTarget.textContent = paidOut > 0 ? format(paidOut) : "–"
    this.paidRowTarget.hidden = paidOut === principal

    const valid = principal > 0 && okMonths && bps !== null && bps <= 10000
    const total = valid ? principal + Math.floor((principal * bps + 5000) / 10000) : 0
    const apr = valid ? this.apr(principal, total, months) : 0

    if (bps === null) {
      this.rateOutTarget.textContent = "Type a rate like 10 or 2.5"
    } else if (bps === 0) {
      this.rateOutTarget.textContent = "0% (no interest)"
    } else if (valid) {
      this.rateOutTarget.textContent = `${this.pct(bps)}, about ${this.pct(apr)} a year (APR)`
    } else {
      this.rateOutTarget.textContent = this.pct(bps)
    }

    if (valid) {
      const base = Math.floor(total / months), last = total - base * (months - 1)
      this.instalmentTarget.textContent = months === 1 ? `One payment of ${format(total)}`
        : base === last ? `${months} payments of ${format(base)}`
        : `${months - 1} × ${format(base)}, then ${format(last)}`
      this.totalTarget.textContent = format(total)
    } else {
      this.instalmentTarget.textContent = "–"
      this.totalTarget.textContent = "–"
    }

    const warn = !joint && valid && this.aprExceeds(principal, total, months)
    this.warningTarget.hidden = !warn
    this.warningTarget.textContent = warn
      ? `That's about ${this.pct(apr)} a year. Zimbabwe's law limits interest on any loan, even between family, to 5% a year at present. Interest above that can't be enforced, and the borrower can claim back what was paid above it for two years. You can still go ahead: the rate is your household's own agreement. Dura doesn't set or advise on rates.`
      : ""
  }

  // "Remove interest": back to 0%, closed again.
  removeInterest(event) {
    event.preventDefault()
    this.rateTarget.value = ""
    this.interestTarget.open = false
    this.update()
  }

  // "10", "2.5", "12.75%" => basis points; "" => 0; unreadable => null.
  rateBps() {
    const raw = this.hasRateTarget ? this.rateTarget.value.trim().replace(/%$/, "").trim() : ""
    if (raw === "") return 0
    if (!/^\d+(\.\d{1,2})?$/.test(raw)) return null
    return Math.round(parseFloat(raw) * 100)
  }

  // Same bisection as Loan.annual_equivalent_bps: instalments due 1..n months
  // after payout, monthly rate x 12, rounded half up to a whole percent.
  apr(principal, total, months) {
    if (total <= principal) return 0
    const base = Math.floor(total / months)
    const pays = Array.from({ length: months }, (_, i) => i === months - 1 ? total - base * (months - 1) : base)
    const value = r => pays.reduce((sum, c, i) => sum + c / Math.pow(1 + r, i + 1), 0)
    let lo = 0, hi = 2
    for (let i = 0; i < 100; i++) {
      const mid = (lo + hi) / 2
      if (value(mid) > principal) lo = mid; else hi = mid
    }
    return Math.round((lo + hi) / 2 * 1200) * 100
  }

  // Same test as Loan.apr_exceeds_warning?: is the APR, before rounding,
  // above the warning rate w? With 1 + w/12 = n/d, the instalments
  // discounted at w/12 are worth more than the principal exactly when
  // sum(c_i * d^(i+1) * n^(m-i-1)) > principal * n^m, in whole numbers.
  aprExceeds(principal, total, months) {
    if (total <= principal) return false
    const base = Math.floor(total / months)
    const d = 120000n, n = d + BigInt(this.annualWarningValue), m = BigInt(months)
    let value = 0n
    for (let i = 0n; i < m; i++) {
      const cents = BigInt(i === m - 1n ? total - base * (months - 1) : base)
      value += cents * d ** (i + 1n) * n ** (m - i - 1n)
    }
    return value > BigInt(principal) * n ** m
  }

  pct(bps) { return `${parseFloat((bps / 100).toFixed(2))}%` }
}
