import { Controller } from "@hotwired/stimulus"

// Mukando Record sheet (M20 #6): once a member is picked, the explainer
// names her ("Tsitsi will be asked to confirm it…"), and the date field
// echoes the picked day unambiguously ("10 Nov 2026"). On the payout form,
// picking another month refreshes that month's pot line and the amount.
export default class extends Controller {
  static targets = ["who", "name", "date", "dateEcho", "potMonth", "pot", "amount"]

  connect() {
    this.pick()
    this.echo()
  }

  pick() {
    if (!this.hasWhoTarget || !this.hasNameTarget) return
    const option = this.whoTarget.selectedOptions[0]
    const name = option && option.value ? (option.dataset.name || option.textContent.trim()) : ""
    this.nameTargets.forEach((el) => { el.textContent = name || el.dataset.fallback })
    this.refreshPot(option)
  }

  // The payout month's pot: what is confirmed and not yet paid out. The
  // amount follows unless she has typed her own.
  refreshPot(option) {
    if (!option || !this.hasPotTarget || option.dataset.pot === undefined) return
    if (this.hasPotMonthTarget) this.potMonthTarget.textContent = option.dataset.month
    this.potTarget.textContent = option.dataset.pot
    if (!this.hasAmountTarget) return
    const amount = this.amountTarget
    if (amount.value === "" || amount.value === amount.dataset.prefilled) {
      amount.value = option.dataset.left || ""
      amount.dataset.prefilled = amount.value
    }
  }

  echo() {
    if (!this.hasDateTarget || !this.hasDateEchoTarget) return
    const value = this.dateTarget.value
    if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) { this.dateEchoTarget.textContent = ""; return }
    const [y, m, d] = value.split("-").map(Number)
    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    this.dateEchoTarget.textContent = `${d} ${months[m - 1]} ${y}`
  }
}
