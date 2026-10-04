import { Controller } from "@hotwired/stimulus"
import { DirectUpload } from "@rails/activestorage"
import { sfx } from "controllers/sound_controller"

// Snap a receipt: shrink to a 1600px long edge in the browser, then Active
// Storage direct upload. The form only carries the signed blob id.
export default class extends Controller {
  static targets = [ "file", "signedId", "label", "submit" ]
  static values = { url: String }

  pick(event) {
    event.preventDefault()
    this.fileTarget.click()
  }

  async upload() {
    const file = this.fileTarget.files[0]
    if (!file) return
    this.labelTarget.innerHTML = "<span>Uploading the receipt…</span>"
    this.submitTarget && (this.submitTarget.dataset.busy = "1")
    try {
      const shrunk = await this.shrink(file)
      const blob = await this.directUpload(shrunk)
      this.signedIdTarget.value = blob.signed_id
      const url = URL.createObjectURL(shrunk)
      this.labelTarget.innerHTML = `<img src="${url}" alt="Receipt"><span>Receipt attached. Tap to retake.</span>`
      sfx("paper")
    } catch (e) {
      this.signedIdTarget.value = ""
      this.labelTarget.innerHTML = "<span style=\"font-size:1.6rem\">📷</span><span>Upload failed. Tap to try again.</span>"
    } finally {
      delete this.submitTarget?.dataset.busy
    }
  }

  shrink(file, max = 1600) {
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
        canvas.toBlob(b => resolve(b ? new File([ b ], "receipt.jpg", { type: "image/jpeg" }) : file), "image/jpeg", .8)
      }
      img.onerror = () => { URL.revokeObjectURL(url); resolve(file) }
      img.src = url
    })
  }

  directUpload(file) {
    return new Promise((resolve, reject) => {
      new DirectUpload(file, this.urlValue).create((error, blob) => error ? reject(error) : resolve(blob))
    })
  }
}
