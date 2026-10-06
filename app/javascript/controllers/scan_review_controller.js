import { Controller } from "@hotwired/stimulus"
import { parse, format } from "lib/money"

// Receipt review: live per-envelope totals, add and remove lines, and the
// "Deduct $X" button. The server re-checks everything on confirm.
export default class extends Controller {
  static targets = [ "lines", "template", "summary", "submit", "paidWith", "line" ]

  connect() { this.update() }

  add(event) {
    event.preventDefault()
    const index = Date.now()
    this.linesTarget.insertAdjacentHTML("beforeend", this.templateTarget.innerHTML.replaceAll("NEW", index))
    this.linesTarget.lastElementChild?.querySelector("input")?.focus()
    this.update()
  }

  remove(event) {
    event.preventDefault()
    event.target.closest("[data-scan-review-target=line]")?.remove()
    this.update()
  }

  update() {
    const totals = new Map()
    let total = 0, skipped = 0
    this.lineTargets.forEach(line => {
      const cents = parse(line.querySelector("[data-field=amount]").value) || 0
      const select = line.querySelector("select")
      const option = select.selectedOptions[0]
      line.classList.toggle("skip", !select.value)
      if (!select.value) { skipped += 1; return }
      total += cents
      const row = totals.get(select.value) || { name: option.dataset.name, balance: Number(option.dataset.balance || 0), cents: 0 }
      row.cents += cents
      totals.set(select.value, row)
    })

    const paid = this.hasPaidWithTarget ? this.paidWithTarget.selectedOptions[0] : null
    const parts = [ ...totals.values() ].map(row => {
      const leaves = paid?.value ? null : row.balance - row.cents
      const warn = leaves !== null && leaves < 0
      return `<li class="${warn ? "warn" : ""}"><span>${this.escape(row.name)}</span><b>${format(-row.cents)}</b>` +
        (leaves === null ? "" : `<small>${warn ? "short by" : "leaves"} ${format(Math.abs(leaves))}</small>`) + "</li>"
    })
    if (paid?.value) {
      const leaves = Number(paid.dataset.balance || 0) - total
      parts.push(`<li class="paid ${leaves < 0 ? "warn" : ""}"><span>Cash from ${this.escape(paid.dataset.name)}</span><b>${format(-total)}</b><small>${leaves < 0 ? "short by" : "leaves"} ${format(Math.abs(leaves))}</small></li>`)
    }
    if (skipped) parts.push(`<li class="muted"><span>${skipped} ${skipped === 1 ? "line" : "lines"} skipped</span></li>`)
    this.summaryTarget.innerHTML = parts.join("")
    this.submitTarget.textContent = total > 0 ? `Deduct ${format(total)}` : "Pick an envelope"
    this.submitTarget.disabled = !(total > 0)
  }

  escape(text) {
    const div = document.createElement("div")
    div.textContent = text || ""
    return div.innerHTML
  }
}
