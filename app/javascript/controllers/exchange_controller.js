import { Controller } from "@hotwired/stimulus"
import { parse, toInput } from "lib/money"

// The exchange sheet: prefill "You got" from the remembered rate for the pair
// (an exact ratio in minor units, from the server) and show the effective
// rate both ways before saving (multi-currency R8, R10). The prefill is a
// suggestion: once the person types "You got" it is theirs. Integer maths.
// Each option of the select carries the pair it means: data-num/den (the
// remembered ratio), data-from-symbol, data-to-symbol and data-last.
export default class extends Controller {
  static targets = [ "from", "to", "toAmount", "rate", "last" ]

  connect() {
    this.typed = this.toAmountTarget.value !== ""
    this.prefill()
  }

  get option() { return this.toTarget.selectedOptions[0] }

  // The destination changed: new remembered rate, new suggestion.
  prefill() {
    this.lastTarget.textContent = this.option?.dataset.last || ""
    this.suggest()
    this.showRate()
  }

  // The destination's currency symbol follows the choice (the exchange sheet).
  symbol() {
    const prefix = this.toAmountTarget.closest(".money-field")?.querySelector(".cur")
    if (prefix && this.option?.dataset.toSymbol) prefix.textContent = this.option.dataset.toSymbol
  }

  fromChanged() {
    this.suggest()
    this.showRate()
  }

  toChanged() {
    this.typed = this.toAmountTarget.value !== ""
    this.showRate()
  }

  suggest() {
    if (this.typed) return
    const num = this.option?.dataset.num, den = this.option?.dataset.den
    const from = parse(this.fromTarget.value)
    if (!(num && den && from > 0)) return
    // round half up: (2·from·num + den) / (2·den)
    const cents = (2n * BigInt(from) * BigInt(num) + BigInt(den)) / (2n * BigInt(den))
    this.toAmountTarget.value = toInput(Number(cents))
  }

  showRate() {
    const from = parse(this.fromTarget.value), to = parse(this.toAmountTarget.value)
    const toSymbol = this.option?.dataset.toSymbol || ""
    const fromSymbol = this.option?.dataset.fromSymbol || ""
    this.rateTarget.textContent = from > 0 && to > 0
      ? `${toSymbol}${perOne(to, from)} per ${fromSymbol}1 · ${fromSymbol}${perOne(from, to)} per ${toSymbol}1`
      : ""
  }
}

// a/b to four decimals at most, rounded half up, with BigInt only.
function perOne(a, b) {
  const scaled = (BigInt(a) * 20000n + BigInt(b)) / (2n * BigInt(b))
  const whole = scaled / 10000n
  const frac = (scaled % 10000n).toString().padStart(4, "0").replace(/0+$/, "")
  return frac ? `${whole}.${frac}` : `${whole}`
}
