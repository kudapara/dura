import { Controller } from "@hotwired/stimulus"

// The Groups table style: each section is a <details>. Which ones are
// collapsed is a per-device choice (BRIEF R6), kept in localStorage per
// household, never sent to the server. Turbo page refreshes morph the table
// (order and group changes, R11); `keep` stops the morph from re-opening a
// section the person collapsed.
export default class extends Controller {
  static values = { household: String }

  connect() { this.apply() }

  apply() {
    const collapsed = this.collapsed
    this.sections.forEach(section => { section.open = !collapsed.has(section.dataset.key) })
  }

  save({ currentTarget: section }) {
    const collapsed = this.collapsed
    section.open ? collapsed.delete(section.dataset.key) : collapsed.add(section.dataset.key)
    try {
      localStorage.setItem(this.storageKey, JSON.stringify([ ...collapsed ]))
    } catch { /* private mode or full: the section still toggles, it just isn't remembered */ }
  }

  keep(event) {
    if (event.target.matches?.("details.tsec") && event.detail?.attributeName === "open") event.preventDefault()
  }

  get sections() { return this.element.querySelectorAll("details.tsec[data-key]") }
  get storageKey() { return `dura:collapsed-groups:${this.householdValue}` }

  get collapsed() {
    try {
      return new Set(JSON.parse(localStorage.getItem(this.storageKey) || "[]"))
    } catch {
      return new Set()
    }
  }
}
