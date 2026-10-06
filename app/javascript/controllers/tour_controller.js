import { Controller } from "@hotwired/stimulus"

// Keeps the "Learn the table" checklist current: any ledger update streamed to
// this page (yours or a partner's) reloads it, so a step ticks off right after
// you do it.
export default class extends Controller {
  static values = { url: String }

  connect() {
    this.onStream = () => {
      clearTimeout(this.timer)
      this.timer = setTimeout(() => this.reload(), 700)
    }
    document.addEventListener("turbo:before-stream-render", this.onStream)
  }

  disconnect() {
    clearTimeout(this.timer)
    document.removeEventListener("turbo:before-stream-render", this.onStream)
  }

  reload() {
    if (!this.element.isConnected) return
    if (this.element.getAttribute("src")) this.element.reload()
    else this.element.src = this.urlValue
  }
}
