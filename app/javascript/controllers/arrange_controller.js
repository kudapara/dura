import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// The Arrange page: drag rows by their handle, or move them one step with the
// up/down buttons (keyboard and screen readers). Nothing is saved until Done
// submits the whole list (BRIEF R10). No settle animation under reduced
// motion (R13).
export default class extends Controller {
  static targets = ["list", "status"]

  connect() {
    if (!this.hasListTarget) return
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.sortable = Sortable.create(this.listTarget, {
      handle: ".grip",
      forceFallback: true, // pointer-driven drag on every browser, not HTML5 DnD
      animation: still ? 0 : 150,
      ghostClass: "is-ghost",
      chosenClass: "is-chosen",
      onEnd: ({ item }) => { this.refresh(); this.announce(item) }
    })
    this.refresh()
  }

  disconnect() {
    this.sortable?.destroy()
    this.sortable = null
  }

  up(event) { this.step(event, -1) }
  down(event) { this.step(event, 1) }

  step(event, direction) {
    event.preventDefault() // JS moves in place; the submit is the no-JS path
    const row = event.currentTarget.closest("li")
    const other = direction < 0 ? row.previousElementSibling : row.nextElementSibling
    if (!other) return
    direction < 0 ? other.before(row) : other.after(row)
    this.refresh()
    // Keep focus on the arrow that was pressed, or its twin once at an end.
    const pressed = row.querySelector(`[data-dir=${direction < 0 ? "up" : "down"}]`)
    const twin = row.querySelector(`[data-dir=${direction < 0 ? "down" : "up"}]`)
    ;(pressed.disabled ? twin : pressed).focus()
    this.announce(row)
  }

  refresh() {
    const rows = this.rows
    rows.forEach((row, i) => {
      row.querySelector("[data-dir=up]").disabled = i === 0
      row.querySelector("[data-dir=down]").disabled = i === rows.length - 1
    })
  }

  announce(row) {
    if (!this.hasStatusTarget) return
    this.statusTarget.textContent = `${row.dataset.name}, ${this.rows.indexOf(row) + 1} of ${this.rows.length}`
  }

  get rows() { return Array.from(this.listTarget.children) }
}
