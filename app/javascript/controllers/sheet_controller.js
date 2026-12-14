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
      if (event.target === this.element && event.detail.attributeName === "open") event.preventDefault()
    }
    this.element.addEventListener("turbo:before-morph-attribute", this.keepClosed)
    this.sync()
  }

  disconnect() {
    this.observer.disconnect()
    document.removeEventListener("sheet:close", this.closeHandler)
    document.removeEventListener("click", this.remember, true)
    document.removeEventListener("turbo:before-render", this.closeForVisit)
    document.removeEventListener("turbo:before-cache", this.closeForVisit)
    this.element.removeEventListener("turbo:before-morph-attribute", this.keepClosed)
    if (this.element.open) this.element.close()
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
