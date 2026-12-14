export function parse(value) {
  const n = Math.round((parseFloat(String(value ?? "").replace(/[^0-9.\-]/g, "")) || 0) * 100)
  return Number.isFinite(n) ? n : 0
}

// symbol: the currency's own (an envelope in another currency than the
// household's); defaults to the household's, from the page.
export function format(cents, symbol) {
  const sym = symbol ?? (document.querySelector('meta[name="currency-symbol"]')?.content || "$")
  const neg = cents < 0, abs = Math.abs(cents)
  const body = abs % 100 === 0 ? String(abs / 100) : (abs / 100).toFixed(2)
  return `${neg ? "-" : ""}${sym}${body}`
}

export function toInput(cents) {
  if (!cents) return ""
  return (cents / 100).toFixed(2).replace(/\.00$/, "").replace(/(\.\d)0$/, "$1")
}
