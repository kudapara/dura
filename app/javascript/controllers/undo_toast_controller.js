import { Controller } from "@hotwired/stimulus"

// A toast with an Undo button (shared/_undo_toast): stays 6 s, longer while
// it is hovered or focused, and goes as soon as Undo is pressed. A new one
// replaces any older undo toast.
export default class extends Controller {
  static values = { ms: { type: Number, default: 6000 } }

  connect() {
    document.querySelectorAll(".undo-toast").forEach(t => { if (t !== this.element) t.remove() })
    this.release()
  }

  disconnect() { clearTimeout(this.timer) }

  hold() { clearTimeout(this.timer) }

  release() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.dismiss(), this.msValue)
  }

  dismiss() {
    clearTimeout(this.timer)
    this.element.classList.add("leaving")
    setTimeout(() => this.element.remove(), 180)
  }
}
