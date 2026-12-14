export function parse(value) {
  const n = Math.round((parseFloat(String(value ?? "").replace(/[^0-9.\-]/g, "")) || 0) * 100)
  return Number.isFinite(n) ? n : 0
}

export function format(cents) {
  const sym = document.querySelector('meta[name="currency-symbol"]')?.content || "$"
  const neg = cents < 0, abs = Math.abs(cents)
  const whole = String(Math.floor(abs / 100)).replace(/\B(?=(\d{3})+(?!\d))/g, ",")
  const body = abs % 100 === 0 ? whole : `${whole}.${String(abs % 100).padStart(2, "0")}`
  return `${neg ? "-" : ""}${sym}${body}`
}

export function toInput(cents) {
  if (!cents) return ""
  return (cents / 100).toFixed(2).replace(/\.00$/, "").replace(/(\.\d)0$/, "$1")
}
