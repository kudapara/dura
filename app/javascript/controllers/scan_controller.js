import { Controller } from "@hotwired/stimulus"
import { toast } from "lib/fx"
import { UploadQueue } from "lib/receipt_files"

// Send receipts to be read. Every scan surface gives the same two ways in:
// "Take a photo" (camera) or "Upload" (gallery, files, screenshots, PDFs;
// several at once). On the scan page files can also be dropped or pasted.
//
// Files go up one by one as direct uploads (progress, retry, remove), then
// the signed ids are posted with a mode: "pages" (one receipt in several
// files, read together) or "separate" (one receipt per file). One file is
// one receipt. Several files from the scan button: we ask.
//
// Surfaces:
// - menu (table header, tour card): a small panel with both choices; a
//   single photo is sent as soon as it is up.
// - page (/receipt_scans/new): drop zone, paste, explicit "Read" buttons.
// - coach (no menu): the files are one receipt, sent when they are up.
export default class extends Controller {
  static targets = [ "file", "camera", "files", "menu", "trigger", "list", "choice", "question", "one", "pages", "separate", "drop" ]
  static values = { url: String, source: String, directUrl: String, maxBytes: Number, maxFiles: Number, maxPages: Number, page: Boolean }

  connect() {
    this.queue = new UploadQueue(this.hasListTarget ? this.listTarget : null, {
      url: this.directUrlValue || "/uploads",
      maxBytes: this.maxBytesValue || 15 * 1048576, maxFiles: this.maxFilesValue || 24,
      action: "scan", onChange: () => this.changed()
    })
  }

  get coach() { return this.sourceValue === "coach" }

  // The header/tour button: open the menu; without one, the file picker.
  pick(event) {
    event.preventDefault()
    if (this.hasMenuTarget) return this.menuTarget.hidden ? this.open() : this.close()
    const input = this.hasFilesTarget ? this.filesTarget : this.fileTarget
    input.click()
  }

  open() {
    this.menuTarget.hidden = false
    this.triggerTarget?.setAttribute("aria-expanded", "true")
    this.menuTarget.querySelector("button")?.focus()
  }

  close() {
    if (!this.hasMenuTarget || this.menuTarget.hidden) return
    if (this.queue.busy || this.sending) return
    this.menuTarget.hidden = true
    this.triggerTarget?.setAttribute("aria-expanded", "false")
    this.queue.clear()
    this.triggerTarget?.focus()
  }

  outside(event) {
    if (this.hasMenuTarget && !this.menuTarget.hidden && !this.element.contains(event.target)) this.close()
  }

  snap(event) {
    event?.preventDefault()
    this.cameraTarget.click()
  }

  browse(event) {
    event?.preventDefault()
    this.filesTarget.click()
  }

  // change on any file input (`upload` is the older action name).
  added(event) {
    const input = event.target
    const files = Array.from(input.files || [])
    input.value = ""
    if (files.length) this.add(files)
  }

  upload(event) { this.added(event) }

  add(files, { auto = false } = {}) {
    // A lone photo from the menu, a shared file, or anything from the coach
    // goes straight on to be read; several files wait for a choice.
    this.auto = auto || this.coach || (!this.pageValue && this.queue.size === 0 && files.length === 1)
    if (!this.hasListTarget) toast(files.length > 1 ? `Uploading ${files.length} files…` : "Uploading the receipt…")
    this.element.setAttribute("aria-busy", "true")
    this.queue.add(files)
  }

  retry(event) { this.queue.retry(event.currentTarget.dataset.uploadId) }
  remove(event) { this.queue.remove(event.currentTarget.dataset.uploadId) }

  changed() {
    const done = this.queue.done.length
    const ready = done > 0 && !this.queue.busy
    if (!this.queue.busy) this.element.removeAttribute("aria-busy")
    if (!this.hasListTarget && this.queue.failed.length && !this.queue.busy) {
      toast(this.queue.failed[0].message)
      this.queue.clear()
      return
    }
    if (this.auto && ready && !this.queue.failed.length) return this.send("pages")
    if (!this.hasChoiceTarget) return

    this.choiceTarget.hidden = done === 0
    const many = done > 1
    if (this.hasOneTarget) this.oneTarget.hidden = many
    this.pagesTarget.hidden = !many
    this.separateTarget.hidden = !many
    const tooMany = done > (this.maxPagesValue || 8)
    this.pagesTarget.textContent = tooMany ? `One receipt takes up to ${this.maxPagesValue || 8} pages` : `One receipt, ${done} pages`
    this.separateTarget.textContent = `${done} separate receipts`
    if (this.hasQuestionTarget) {
      this.questionTarget.textContent = many ? "Are these pages of one receipt (a long slip in parts, front and back), or separate receipts?" : ""
      this.questionTarget.hidden = !many
    }
    for (const button of [ this.hasOneTarget && this.oneTarget, this.pagesTarget, this.separateTarget ].filter(Boolean)) {
      button.disabled = !ready || this.sending
    }
    if (tooMany) this.pagesTarget.disabled = true
  }

  sendOne(event) { event.preventDefault(); this.send("pages") }
  sendPages(event) { event.preventDefault(); this.send("pages") }
  sendSeparate(event) { event.preventDefault(); this.send("separate") }

  // The page form without a button press (Enter): treat as one receipt only
  // when there is one file; otherwise ask.
  submit(event) {
    event.preventDefault()
    if (this.queue.done.length === 1) this.send("pages")
  }

  async send(mode) {
    if (this.sending) return
    if (this.queue.busy) return toast("Wait a moment: still uploading.")
    if (this.queue.failed.length) return toast("A file didn't upload. Retry it or remove it.")
    const ids = this.queue.signedIds
    if (!ids.length) return toast("Add a photo or a PDF of the receipt first.")
    this.sending = true
    this.changed()
    this.element.setAttribute("aria-busy", "true")
    if (!this.coach) toast(mode === "separate" && ids.length > 1 ? `Reading ${ids.length} receipts…` : "Reading the receipt…")
    try {
      const body = new FormData()
      ids.forEach(id => body.append("signed_ids[]", id))
      body.append("mode", mode)
      if (this.coach) body.append("source", "coach")
      const response = await fetch(this.urlValue, {
        method: "POST", body, credentials: "same-origin",
        headers: { "X-CSRF-Token": this.csrf(), Accept: this.coach ? "text/vnd.turbo-stream.html" : "application/json" }
      })
      if (this.coach) {
        window.Turbo.renderStreamMessage(await response.text())
        this.dispatch("sent")
        this.queue.clear()
      } else {
        const data = await response.json().catch(() => ({}))
        if (data.url) {
          this.queue.clear()
          window.Turbo.visit(data.url)
        } else {
          toast(data.error || "That didn't send. Try again.")
        }
      }
    } catch {
      toast("That didn't send. Check your connection and try again.")
    } finally {
      this.sending = false
      this.auto = false
      this.element.removeAttribute("aria-busy")
      this.changed()
    }
  }

  // Drag and drop, and paste (the scan page).
  over(event) {
    if (!event.dataTransfer?.types?.includes("Files")) return
    event.preventDefault()
    this.dropTarget?.classList.add("over")
  }

  leave() { this.dropTarget?.classList.remove("over") }

  drop(event) {
    if (!event.dataTransfer?.files?.length) return
    event.preventDefault()
    this.leave()
    this.add(Array.from(event.dataTransfer.files))
  }

  paste(event) {
    const files = Array.from(event.clipboardData?.files || [])
    if (!files.length) return
    event.preventDefault()
    this.add(files.map((f, i) => f.name && f.name !== "image.png" ? f : new File([ f ], `pasted-${Date.now()}-${i + 1}.${(f.type.split("/")[1] || "png")}`, { type: f.type })))
  }

  csrf() {
    return document.querySelector('meta[name="csrf-token"]')?.content || ""
  }
}
