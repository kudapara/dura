import { Controller } from "@hotwired/stimulus"

// Bottom sheet = the prototype panel. Content arrives in <turbo-frame id="sheet">;
// the veil opens whenever the frame has content and closes when it's emptied.
export default class extends Controller {
  static targets = [ "frame" ]

  connect() {
    this.observer = new MutationObserver(() => this.sync())
    this.observer.observe(this.frameTarget, { childList: true })
    this.closeHandler = () => this.close()
    document.addEventListener("sheet:close", this.closeHandler)
    this.sync()
  }

  disconnect() {
    this.observer.disconnect()
    document.removeEventListener("sheet:close", this.closeHandler)
  }

  sync() {
    const open = this.frameTarget.children.length > 0
    this.element.classList.toggle("on", open)
    document.documentElement.style.overflow = open ? "hidden" : ""
    if (open) {
      const focus = this.frameTarget.querySelector("[autofocus]")
      if (focus) setTimeout(() => focus.focus(), 300)
    }
  }

  backdrop(event) {
    if (event.target === this.element) this.close()
  }

  keydown(event) {
    if (event.key === "Escape" && this.element.classList.contains("on")) this.close()
  }

  close() {
    this.frameTarget.removeAttribute("src")
    this.frameTarget.removeAttribute("complete")
    this.frameTarget.innerHTML = ""
  }
}
