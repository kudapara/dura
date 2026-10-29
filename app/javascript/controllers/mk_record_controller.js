import { Controller } from "@hotwired/stimulus"

// Mukando Record sheet (M20 #6): once a member is picked, the explainer
// names her ("Tsitsi will be asked to confirm it…"), and the date field
// echoes the picked day unambiguously ("10 Nov 2026").
export default class extends Controller {
  static targets = ["who", "name", "date", "dateEcho"]

  connect() {
    this.pick()
    this.echo()
  }

  pick() {
    if (!this.hasWhoTarget || !this.hasNameTarget) return
    const option = this.whoTarget.selectedOptions[0]
    const name = option && option.value ? (option.dataset.name || option.textContent.trim()) : ""
    this.nameTargets.forEach((el) => { el.textContent = name || el.dataset.fallback })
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
