import { Controller } from "@hotwired/stimulus"
import { toast } from "lib/fx"

// Snap or pick a receipt and send it to be read. Photos are shrunk in the
// browser to a 2000px long edge first (enough for small print, far smaller
// upload); PDFs go as they are. From the header it opens the review page;
// from the coach the answer is a Turbo Stream into the thread.
export default class extends Controller {
  static targets = [ "file" ]
  static values = { url: String, source: String }

  pick(event) {
    event.preventDefault()
    this.fileTarget.click()
  }

  async upload() {
    const file = this.fileTarget.files[0]
    if (!file) return
    const coach = this.sourceValue === "coach"
    this.element.setAttribute("aria-busy", "true")
    if (!coach) toast("Reading the receipt…")
    try {
      const body = new FormData()
      body.append("image", await this.shrink(file))
      if (coach) body.append("source", "coach")
      const response = await fetch(this.urlValue, {
        method: "POST", body, credentials: "same-origin",
        headers: { "X-CSRF-Token": this.csrf(), Accept: coach ? "text/vnd.turbo-stream.html" : "application/json" }
      })
      if (coach) {
        window.Turbo.renderStreamMessage(await response.text())
        this.dispatch("sent")
      } else {
        const data = await response.json().catch(() => ({}))
        if (data.url) window.Turbo.visit(data.url)
        else toast(data.error || "That didn't upload. Try again.")
      }
    } catch {
      toast("That didn't upload. Check your connection and try again.")
    } finally {
      this.element.removeAttribute("aria-busy")
      this.fileTarget.value = ""
    }
  }

  csrf() {
    return document.querySelector('meta[name="csrf-token"]')?.content || ""
  }

  shrink(file, max = 2000) {
    if (!file.type.startsWith("image/") || file.type === "image/gif") return Promise.resolve(file)
    return new Promise(resolve => {
      const img = new Image()
      const url = URL.createObjectURL(file)
      img.onload = () => {
        const scale = Math.min(1, max / Math.max(img.width, img.height))
        const canvas = document.createElement("canvas")
        canvas.width = Math.round(img.width * scale)
        canvas.height = Math.round(img.height * scale)
        canvas.getContext("2d").drawImage(img, 0, 0, canvas.width, canvas.height)
        URL.revokeObjectURL(url)
        canvas.toBlob(b => resolve(b ? new File([ b ], "receipt.jpg", { type: "image/jpeg" }) : file), "image/jpeg", .85)
      }
      img.onerror = () => { URL.revokeObjectURL(url); resolve(file) }
      img.src = url
    })
  }
}
