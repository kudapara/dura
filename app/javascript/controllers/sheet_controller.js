import { Controller } from "@hotwired/stimulus"

// The sheet: a native <dialog> opened with showModal(), so the browser gives us
// the focus trap, Escape, an inert page behind and the top layer. Content
// arrives in <turbo-frame id="sheet">; the dialog opens when the frame has
// content and empties when it closes. Its accessible name is the sheet's own
// title (#sheet-title, rendered by ApplicationHelper#sheet).
//
// Shape (sheets.css): a bottom sheet on phones; from 960 px a right-hand
// drawer, or a centred dialog when the content asks for one
// (sheet(variant: :dialog) puts data-sheet-variant on .sheet-head) or the
// link that opened it does (data-sheet-variant="dialog").
//
// Phones: drag the handle down to close (past a third of the height, or a
// quick flick), and the sheet rides above the on-screen keyboard: --kb and
// --vvh come from visualViewport.
const DESKTOP = window.matchMedia("(min-width: 960px)")

export default class extends Controller {
  static targets = [ "frame" ]

  connect() {
    this.observer = new MutationObserver(() => this.sync())
    this.observer.observe(this.frameTarget, { childList: true })
    this.closeHandler = () => this.close()
    document.addEventListener("sheet:close", this.closeHandler)
    // Remember what opened the sheet, to hand focus back when it closes.
    this.remember = (event) => {
      const opener = event.target.closest?.("[data-turbo-frame='sheet']")
      if (opener && !this.element.contains(opener)) {
        this.opener = opener
        this.openerVariant = opener.dataset.sheetVariant
      }
    }
    document.addEventListener("click", this.remember, true)
    // A page visit or a morph refresh must close the dialog properly: a morph
    // that only drops the open attribute leaves it modal (invisible, but still
    // in the top layer and swallowing every click). The same goes for the
    // snapshot Turbo caches for the back button.
    this.closeForVisit = () => {
      if (this.element.open) this.element.close()
      this.frameTarget.replaceChildren()
    }
    document.addEventListener("turbo:before-render", this.closeForVisit)
    document.addEventListener("turbo:before-cache", this.closeForVisit)
    this.keepClosed = (event) => {
      if (event.target === this.element && [ "open", "data-variant", "style", "class" ].includes(event.detail.attributeName)) event.preventDefault()
    }
    this.element.addEventListener("turbo:before-morph-attribute", this.keepClosed)
    // Keyboard: keep the sheet above it (iOS and Android resize the visual viewport only).
    this.viewport = () => this.fitViewport()
    window.visualViewport?.addEventListener("resize", this.viewport)
    window.visualViewport?.addEventListener("scroll", this.viewport)
    this.sync()
  }

  disconnect() {
    this.observer.disconnect()
    document.removeEventListener("sheet:close", this.closeHandler)
    document.removeEventListener("click", this.remember, true)
    document.removeEventListener("turbo:before-render", this.closeForVisit)
    document.removeEventListener("turbo:before-cache", this.closeForVisit)
    this.element.removeEventListener("turbo:before-morph-attribute", this.keepClosed)
    window.visualViewport?.removeEventListener("resize", this.viewport)
    window.visualViewport?.removeEventListener("scroll", this.viewport)
    this.endDrag()
    if (this.element.open) this.element.close()
    clearTimeout(this.clearTimer)
  }

  sync() {
    const hasContent = this.frameTarget.children.length > 0
    if (hasContent) {
      clearTimeout(this.clearTimer)
      const marked = this.frameTarget.querySelector("[data-sheet-variant]")?.dataset.sheetVariant
      const variant = marked || this.openerVariant || "drawer"
      if (this.element.dataset.variant !== variant) this.element.dataset.variant = variant
      if (!this.element.open) {
        if (!this.opener && document.activeElement !== document.body) this.opener = document.activeElement
        this.fitViewport()
        this.element.showModal()
      }
      const focus = this.frameTarget.querySelector("[autofocus]")
      if (focus) requestAnimationFrame(() => focus.focus())
    } else if (this.element.open) {
      this.element.close()
    }
  }

  fitViewport() {
    const vv = window.visualViewport
    if (!vv || DESKTOP.matches) {
      this.element.style.removeProperty("--kb")
      this.element.style.removeProperty("--vvh")
      return
    }
    const keyboard = Math.max(0, window.innerHeight - vv.height - vv.offsetTop)
    this.element.style.setProperty("--kb", `${Math.round(keyboard)}px`)
    this.element.style.setProperty("--vvh", `${Math.round(vv.height)}px`)
  }

  // A click on the backdrop lands on the <dialog> itself.
  backdrop(event) {
    if (event.target === this.element && !this.dragged) this.close()
    this.dragged = false
  }

  // Escape: let the dialog close, then clean up in closed().
  cancel() {}

  close() {
    if (this.element.open) this.element.close()
    else this.clear()
  }

  closed() {
    // Keep the content during the exit transition, then empty the frame.
    clearTimeout(this.clearTimer)
    this.clearTimer = setTimeout(() => this.clear(), 300)
    const opener = this.opener
    this.opener = null
    this.openerVariant = null
    if (opener?.isConnected) opener.focus({ preventScroll: true })
  }

  clear() {
    if (this.element.open) return
    this.element.style.removeProperty("transform")
    this.element.style.removeProperty("transition")
    this.frameTarget.removeAttribute("src")
    this.frameTarget.removeAttribute("complete")
    this.frameTarget.innerHTML = ""
  }

  // ---------- drag the handle down to close (phones) ----------
  dragStart(event) {
    if (DESKTOP.matches || event.button > 0) return
    event.preventDefault()
    this.drag = { y: event.clientY, t: event.timeStamp, dy: 0, v: 0, h: this.element.offsetHeight, id: event.pointerId }
    event.target.setPointerCapture?.(event.pointerId)
    this.element.classList.add("dragging")
    this.onMove = (e) => this.dragMove(e)
    this.onUp = (e) => this.dragEnd(e)
    window.addEventListener("pointermove", this.onMove)
    window.addEventListener("pointerup", this.onUp)
    window.addEventListener("pointercancel", this.onUp)
  }

  dragMove(event) {
    if (!this.drag || event.pointerId !== this.drag.id) return
    const dy = event.clientY - this.drag.y
    const dt = Math.max(1, event.timeStamp - this.drag.t)
    this.drag.v = (dy - this.drag.dy) / dt
    this.drag.dy = dy
    this.drag.t = event.timeStamp
    // Down follows the finger; up resists (a sixth of the distance).
    const offset = dy > 0 ? dy : dy / 6
    this.element.style.transform = `translateY(${offset}px)`
    if (Math.abs(dy) > 4) this.dragged = true
  }

  dragEnd(event) {
    if (!this.drag || (event && event.pointerId !== this.drag.id)) return
    const { dy, v, h } = this.drag
    this.endDrag()
    if (dy > h / 3 || (dy > 24 && v > 0.5)) {
      // Carry on down from where the finger let go.
      this.element.style.transition = "transform var(--d-2) var(--ease-in), opacity var(--d-2) ease, overlay var(--d-2) allow-discrete, display var(--d-2) allow-discrete"
      this.element.style.transform = "translateY(100%)"
      this.close()
    } else {
      // Settle back with the spring.
      this.element.style.transition = "transform var(--d-3) var(--spring)"
      this.element.style.removeProperty("transform")
      setTimeout(() => this.element.style.removeProperty("transition"), 300)
    }
  }

  endDrag() {
    this.drag = null
    this.element.classList.remove("dragging")
    if (this.onMove) {
      window.removeEventListener("pointermove", this.onMove)
      window.removeEventListener("pointerup", this.onUp)
      window.removeEventListener("pointercancel", this.onUp)
      this.onMove = this.onUp = null
    }
  }
}
