import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"

// Count cash: show the difference against the app and ask for a reason.
export default class extends Controller {
  static targets = [ "counted", "diff", "reasons", "matchButton", "adjustButton", "fixButtons", "spendLink" ]
  static values = { expected: Number, spendUrl: String }

  connect() { this.update() }

  update() {
    const raw = this.countedTarget.value.trim()
    if (raw === "") {
      this.diffTarget.textContent = ""
      this.matchButtonTarget.textContent = "Record the count"
      this.toggle(true, false)
      return
    }
    const diff = parse(raw) - this.expectedValue
    if (diff === 0) {
      this.diffTarget.textContent = "Matches what the app says"
      this.diffTarget.className = "diff ok"
      this.matchButtonTarget.textContent = "Matches: mark as counted"
      this.toggle(true, false)
    } else {
      this.diffTarget.textContent = diff < 0 ? `${format(-diff)} less than the app says` : `${format(diff)} more than the app says`
      this.diffTarget.className = "diff warn"
      if (this.hasAdjustButtonTarget) this.adjustButtonTarget.textContent = `Record ${format(Math.abs(diff))} ${diff < 0 ? "less" : "more"}`
      this.toggle(false, true)
      if (this.hasSpendLinkTarget) {
        this.spendLinkTarget.hidden = diff > 0
        const url = new URL(this.spendUrlValue, location.origin)
        url.searchParams.set("amount", ((-diff) / 100).toFixed(2))
        this.spendLinkTarget.href = url.pathname + url.search
      }
    }
  }

  toggle(matched, differs) {
    this.matchButtonTarget.hidden = !matched
    this.reasonsTarget.hidden = !differs
    this.fixButtonsTarget.hidden = !differs
  }
}
