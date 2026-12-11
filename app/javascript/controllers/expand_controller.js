import { Controller } from "@hotwired/stimulus"

// Entry text that never hides what someone wrote: the title and the note are
// clamped to one line until the row is opened, then they wrap in full. The
// text is a real <button aria-expanded>, so tapping, Enter and Space all work,
// and screen readers hear the state. A row whose text already fits is measured
// once and left as plain text: no tab stop for a toggle that changes nothing.
export default class extends Controller {
  connect() {
    this.measure()
    // Widths are only final once the fonts are in; re-measure then.
    document.fonts?.ready.then(() => this.measure())
  }

  toggle() {
    if (this.element.classList.contains("fits")) return
    const open = this.element.getAttribute("aria-expanded") === "true"
    this.element.setAttribute("aria-expanded", open ? "false" : "true")
  }

  measure() {
    if (this.element.getAttribute("aria-expanded") === "true") return
    const truncated = this.truncated
    this.element.classList.toggle("fits", !truncated)
    this.element.tabIndex = truncated ? 0 : -1
    if (truncated) this.element.setAttribute("aria-expanded", "false")
    else this.element.removeAttribute("aria-expanded")
  }

  get truncated() {
    return [ ...this.element.querySelectorAll(".t, .n") ].some(el => el.scrollWidth > el.clientWidth + 1)
  }
}
