// The browser half of app/models/money.rb: the same display rule (always
// cents, grouped thousands, a true minus sign U+2212).
export const MINUS = "−"

export function parse(value) {
  const n = Math.round((parseFloat(String(value ?? "").replace(MINUS, "-").replace(/[^0-9.\-]/g, "")) || 0) * 100)
  return Number.isFinite(n) ? n : 0
}

export function symbol() {
  return document.querySelector('meta[name="currency-symbol"]')?.content || "$"
}

// sym: the currency's own (an envelope in another currency than the
// household's); defaults to the household's, from the page. Every currency
// Dura knows today has two minor units.
export function format(cents, sym) {
  sym = sym ?? symbol()
  const neg = cents < 0, abs = Math.abs(Math.round(cents))
  const whole = String(Math.floor(abs / 100)).replace(/\B(?=(\d{3})+(?!\d))/g, ",")
  return `${neg ? MINUS : ""}${sym}${whole}.${String(abs % 100).padStart(2, "0")}`
}

export function toInput(cents) {
  if (!cents) return ""
  return (cents / 100).toFixed(2).replace(/\.00$/, "")
}

// "1234.5" -> "1,234.5" while typing: group the whole part, keep what the
// person typed after the point (at most two digits).
export function groupTyped(raw) {
  let s = String(raw ?? "").replace(/[^0-9.]/g, "")
  const dot = s.indexOf(".")
  let whole = dot === -1 ? s : s.slice(0, dot)
  let frac = dot === -1 ? null : s.slice(dot + 1).replace(/\./g, "").slice(0, 2)
  whole = whole.replace(/^0+(?=\d)/, "")
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",")
  return frac === null ? grouped : `${grouped || "0"}.${frac}`
}
