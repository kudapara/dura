import { Controller } from "@hotwired/stimulus"

// The sheet: a native <dialog> opened with showModal(), so the browser gives us
// the focus trap, Escape, an inert page behind and the top layer. Content
// arrives in <turbo-frame id="sheet">; the dialog opens when the frame has
// content and empties when it closes. A bottom sheet on phones, a centred
// dialog from 960 px (sheets.css). Its accessible name is the sheet's own
// title (#sheet-title, rendered by ApplicationHelper#sheet).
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
      if (opener && !this.element.contains(opener)) this.opener = opener
    }
    document.addEventListener("click", this.remember, true)
    this.sync()
  }

  disconnect() {
    this.observer.disconnect()
    document.removeEventListener("sheet:close", this.closeHandler)
    document.removeEventListener("click", this.remember, true)
    clearTimeout(this.clearTimer)
  }

  sync() {
    const hasContent = this.frameTarget.children.length > 0
    if (hasContent) {
      clearTimeout(this.clearTimer)
      if (!this.element.open) {
        if (!this.opener && document.activeElement !== document.body) this.opener = document.activeElement
        this.element.showModal()
      }
      const focus = this.frameTarget.querySelector("[autofocus]")
      if (focus) requestAnimationFrame(() => focus.focus())
    } else if (this.element.open) {
      this.element.close()
    }
  }

  // A click on the backdrop lands on the <dialog> itself.
  backdrop(event) {
    if (event.target === this.element) this.close()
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
    if (opener?.isConnected) opener.focus({ preventScroll: true })
  }

  clear() {
    if (this.element.open) return
    this.frameTarget.removeAttribute("src")
    this.frameTarget.removeAttribute("complete")
    this.frameTarget.innerHTML = ""
  }
}
