import { Controller } from "@hotwired/stimulus"
import { groupTyped } from "lib/money"

// The money field (ApplicationHelper#money_input): groups thousands as the
// person types without moving the caret, turns a typed comma into the decimal
// point (some phone keypads offer only a comma), and clears a server error as
// soon as the amount changes. Listeners read the value as before:
// lib/money.js parse() ignores the grouping commas, and so does Money.parse.
export default class extends Controller {
  static targets = [ "input" ]

  connect() { this.format() }

  guard(event) {
    if (event.data === "," && !this.inputTarget.value.includes(".")) {
      event.preventDefault()
      this.insert(".")
      return
    }
    // Deleting a grouping comma alone would do nothing (it comes straight
    // back): take the digit beyond it too.
    const input = this.inputTarget
    const start = input.selectionStart, end = input.selectionEnd
    if (start === null || start !== end) return
    if (event.inputType === "deleteContentBackward" && start > 1 && input.value[start - 1] === ",") {
      event.preventDefault()
      input.setSelectionRange(start - 2, start)
      this.insert("")
    } else if (event.inputType === "deleteContentForward" && input.value[start] === ",") {
      event.preventDefault()
      input.setSelectionRange(start, start + 2)
      this.insert("")
    }
  }

  format() {
    const input = this.inputTarget
    const before = input.value
    const caret = input.selectionStart ?? before.length
    const digitsBefore = before.slice(0, caret).replace(/[^0-9.]/g, "").length
    const after = groupTyped(before)
    if (after !== before) {
      input.value = after
      if (document.activeElement === input) {
        let pos = 0, seen = 0
        while (pos < after.length && seen < digitsBefore) { if (/[0-9.]/.test(after[pos])) seen++; pos++ }
        input.setSelectionRange(pos, pos)
      }
    }
    if (input.getAttribute("aria-invalid") === "true" && input.dataset.serverValue !== undefined && input.value !== input.dataset.serverValue) this.clearError()
    input.dataset.serverValue ??= input.value
    this.size()
  }

  // Browsers without field-sizing: the hero field grows with its figure.
  size() {
    if (!this.element.classList.contains("money-hero") || CSS.supports("field-sizing", "content")) return
    const input = this.inputTarget
    input.style.width = `${Math.max((input.value || input.placeholder).length, 2) + .4}ch`
  }

  // "12." reads as unfinished: drop the lone point when the field is left.
  tidy() {
    const input = this.inputTarget
    if (input.value.endsWith(".")) input.value = input.value.slice(0, -1)
  }

  clearError() {
    const input = this.inputTarget
    input.removeAttribute("aria-invalid")
    const error = document.getElementById(`${input.id}_error`)
    if (error?.classList.contains("field-err") && !error.dataset.live) error.remove()
  }

  insert(text) {
    const input = this.inputTarget
    const start = input.selectionStart ?? input.value.length, end = input.selectionEnd ?? start
    input.value = input.value.slice(0, start) + text + input.value.slice(end)
    input.setSelectionRange(start + text.length, start + text.length)
    input.dispatchEvent(new Event("input", { bubbles: true }))
  }
}
