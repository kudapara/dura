import { Controller } from "@hotwired/stimulus"
import { sfx } from "controllers/sound_controller"
import { toast } from "lib/fx"
import { UploadQueue } from "lib/receipt_files"

// Receipt files on a spend: "Take a photo" (camera) or "Upload" (gallery,
// files, screenshots, PDFs; several at once). Photos are shrunk to a 1600px
// long edge in the browser, then each file is a direct upload with progress
// and retry. The form only carries the signed blob ids (`field`).
// With `auto`, the form submits itself once every file is up (adding
// receipts to a recorded entry).
export default class extends Controller {
  static targets = [ "camera", "files", "list", "ids", "submit" ]
  static values = { url: String, field: String, maxBytes: Number, maxFiles: Number, auto: Boolean }

  connect() {
    this.queue = new UploadQueue(this.listTarget, {
      url: this.urlValue, maxBytes: this.maxBytesValue, maxFiles: this.maxFilesValue,
      shrinkTo: 1600, action: "receipt", onChange: () => this.changed()
    })
    this.form = this.element.closest("form") || this.element
    this.guard = event => this.beforeSubmit(event)
    this.form.addEventListener("submit", this.guard)
  }

  disconnect() {
    this.form?.removeEventListener("submit", this.guard)
  }

  snap(event) {
    event.preventDefault()
    this.cameraTarget.click()
  }

  browse(event) {
    event.preventDefault()
    this.filesTarget.click()
  }

  added(event) {
    const input = event.target
    if (input.files.length) this.queue.add(input.files)
    input.value = ""
  }

  retry(event) { this.queue.retry(event.currentTarget.dataset.uploadId) }
  remove(event) { this.queue.remove(event.currentTarget.dataset.uploadId) }

  changed() {
    this.idsTarget.innerHTML = ""
    for (const id of this.queue.signedIds) {
      const input = document.createElement("input")
      input.type = "hidden"
      input.name = this.fieldValue
      input.value = id
      this.idsTarget.appendChild(input)
    }
    this.element.dataset.files = this.queue.size
    const done = this.queue.done.length
    if (done > (this.lastDone || 0)) sfx("paper")
    this.lastDone = done
    if (this.autoValue && this.queue.size && !this.queue.busy && !this.queue.failed.length && !this.submitted) {
      this.submitted = true
      this.form.requestSubmit()
    }
  }

  beforeSubmit(event) {
    if (this.queue.busy) {
      event.preventDefault()
      toast("Wait a moment: the receipt is still uploading.")
    } else if (this.queue.failed.length) {
      event.preventDefault()
      toast(this.queue.failed.every(i => i.fatal) ? "Remove the file that can't be attached first." : "A receipt didn't upload. Retry it or remove it.")
    }
  }
}
