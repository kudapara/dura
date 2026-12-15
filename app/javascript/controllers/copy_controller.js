import { Controller } from "@hotwired/stimulus"
import { toast } from "lib/fx"

// Copy a value (feed URL, receipts address, API token, join code). The button
// says "Copied" for a moment, so the confirmation sits where the eye is; the
// toast carries it to screen readers.
export default class extends Controller {
  static targets = [ "source", "button" ]

  async copy() {
    const value = this.sourceTarget.value ?? this.sourceTarget.textContent
    try {
      await navigator.clipboard.writeText(value.trim())
      this.flip()
      toast("Copied")
    } catch {
      if (this.sourceTarget.select) this.sourceTarget.select()
    }
  }

  flip() {
    if (!this.hasButtonTarget) return
    const label = this.buttonTarget.querySelector("span")
    if (!label) return
    clearTimeout(this.timer)
    this.original ??= label.textContent
    label.textContent = "Copied"
    this.buttonTarget.dataset.copied = ""
    this.timer = setTimeout(() => {
      label.textContent = this.original
      delete this.buttonTarget.dataset.copied
    }, 1600)
  }

  disconnect() { clearTimeout(this.timer) }
}
