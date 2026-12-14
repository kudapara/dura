import { Controller } from "@hotwired/stimulus"

// A popover menu (role="menu"): the native popover attribute gives the top
// layer, light dismiss and Escape; this adds the menu keyboard model. Opening
// it focuses the first item (or the checked one); arrows, Home and End move
// between items; Tab closes it. Focus returns to the trigger on close.
export default class extends Controller {
  static targets = [ "item" ]

  connect() {
    this.onToggle = (event) => {
      if (event.newState === "open") {
        this.opener = document.activeElement
        const start = this.itemTargets.find(i => i.getAttribute("role") === "menuitemradio" && i.getAttribute("aria-checked") === "true" && i.tabIndex >= 0) || this.enabled[0]
        requestAnimationFrame(() => start?.focus({ preventScroll: true }))
        document.querySelectorAll(`[popovertarget="${this.element.id}"]`).forEach(t => t.setAttribute("aria-expanded", "true"))
      } else {
        document.querySelectorAll(`[popovertarget="${this.element.id}"]`).forEach(t => t.setAttribute("aria-expanded", "false"))
        if (this.element.contains(document.activeElement) && this.opener?.isConnected) this.opener.focus({ preventScroll: true })
      }
    }
    this.onKey = (event) => this.key(event)
    this.element.addEventListener("toggle", this.onToggle)
    this.element.addEventListener("keydown", this.onKey)
  }

  disconnect() {
    this.element.removeEventListener("toggle", this.onToggle)
    this.element.removeEventListener("keydown", this.onKey)
  }

  get enabled() {
    return this.itemTargets.filter(i => !i.hidden && !i.disabled && i.getClientRects().length)
  }

  key(event) {
    const items = this.enabled
    const i = items.indexOf(document.activeElement)
    let next
    if (event.key === "ArrowDown") next = items[(i + 1) % items.length]
    else if (event.key === "ArrowUp") next = items[(i - 1 + items.length) % items.length]
    else if (event.key === "Home") next = items[0]
    else if (event.key === "End") next = items[items.length - 1]
    else if (event.key === "Tab") { this.element.hidePopover(); return }
    if (next) { event.preventDefault(); next.focus() }
  }
}
