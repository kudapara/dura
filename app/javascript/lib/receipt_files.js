import { DirectUpload } from "@rails/activestorage"

// Receipt files in the browser: check, shrink, direct-upload with progress,
// retry. Used by the spend sheet (receipt_controller) and every scan surface
// (scan_controller). The server checks everything again (Receipts::Media
// reads the type from the file's bytes); this only spares a wasted upload.

const TYPES = [ "image/jpeg", "image/png", "image/webp", "image/heic", "image/heif", "application/pdf" ]
const EXT = { jpg: "image/jpeg", jpeg: "image/jpeg", png: "image/png", webp: "image/webp", heic: "image/heic", heif: "image/heif", pdf: "application/pdf" }
const SHRINKABLE = [ "image/jpeg", "image/png", "image/webp" ]

// Some browsers leave the type empty for .heic, or report a generic one.
export function normalize(file) {
  const ext = (file.name || "").split(".").pop().toLowerCase()
  const type = TYPES.includes(file.type) ? file.type : EXT[ext]
  if (!type || type === file.type) return file
  return new File([ file ], file.name, { type, lastModified: file.lastModified })
}

export function problem(file, maxBytes) {
  const name = file.name || "That file"
  if (!TYPES.includes(file.type)) return `${name} isn't a photo (JPEG, PNG, WebP, HEIC) or a PDF.`
  if (file.size === 0) return `${name} is empty.`
  if (file.size > maxBytes) return `${name} is over ${Math.round(maxBytes / 1048576)} MB. Take a photo of it instead, or shrink the PDF.`
  return null
}

// Long edge down to `max` px as JPEG (drops EXIF too). HEIC and PDFs go as
// they are; the server converts HEIC.
export function shrink(file, max = 2000, quality = .85) {
  if (!SHRINKABLE.includes(file.type)) return Promise.resolve(file)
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
      const name = (file.name || "receipt").replace(/\.[^.]+$/, "") + ".jpg"
      canvas.toBlob(b => resolve(b && b.size < file.size * 1.2 ? new File([ b ], name, { type: "image/jpeg" }) : file), "image/jpeg", quality)
    }
    img.onerror = () => { URL.revokeObjectURL(url); resolve(file) }
    img.src = url
  })
}

function directUpload(file, url, onProgress) {
  return new Promise((resolve, reject) => {
    const delegate = {
      directUploadWillStoreFileWithXHR(xhr) {
        xhr.upload.addEventListener("progress", e => e.lengthComputable && onProgress(e.loaded / e.total))
      }
    }
    new DirectUpload(file, url, delegate).create((error, blob) => error ? reject(error) : resolve(blob))
  })
}

function serverMessage(error) {
  const text = String(error || "")
  const match = text.match(/"error":"([^"]+)"/)
  return match ? match[1] : null
}

const esc = s => String(s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c])

// A list of files being uploaded, rendered into `list` (a <ul>). Each row
// shows a preview, progress, and Retry / Remove. `onChange` runs whenever a
// row changes state.
export class UploadQueue {
  constructor(list, { url, maxBytes, maxFiles, action, shrinkTo = 2000, onChange = () => {} }) {
    this.actionPrefix = action
    this.list = list
    this.url = url
    this.maxBytes = maxBytes
    this.maxFiles = maxFiles
    this.shrinkTo = shrinkTo
    this.onChange = onChange
    this.items = []
  }

  get done() { return this.items.filter(i => i.state === "done") }
  get busy() { return this.items.some(i => i.state === "uploading") }
  get failed() { return this.items.filter(i => i.state === "failed") }
  get signedIds() { return this.done.map(i => i.signedId) }
  get size() { return this.items.length }

  add(files) {
    const added = []
    for (const raw of Array.from(files)) {
      const file = normalize(raw)
      const item = { id: crypto.randomUUID?.() || String(Math.random()), file, state: "uploading", progress: 0 }
      const problemText = this.items.length >= this.maxFiles ? `Up to ${this.maxFiles} files at a time.` : problem(file, this.maxBytes)
      if (problemText) Object.assign(item, { state: "failed", message: problemText, fatal: true })
      this.items.push(item)
      this.render(item)
      if (!item.fatal) this.start(item)
      added.push(item)
    }
    this.onChange()
    return added
  }

  async start(item) {
    Object.assign(item, { state: "uploading", progress: 0, message: null })
    this.render(item)
    try {
      const file = await shrink(item.file, this.shrinkTo)
      item.preview ||= file.type.startsWith("image/") && file.type !== "image/heic" && file.type !== "image/heif" ? URL.createObjectURL(file) : null
      const blob = await directUpload(file, this.url, p => { item.progress = p; this.render(item) })
      Object.assign(item, { state: "done", signedId: blob.signed_id, progress: 1 })
    } catch (error) {
      const message = serverMessage(error)
      Object.assign(item, { state: "failed", message: message || "Upload failed. Check your connection and retry.", fatal: !!message })
    }
    this.render(item)
    this.onChange()
  }

  retry(id) {
    const item = this.items.find(i => i.id === id)
    if (item && item.state === "failed" && !item.fatal) this.start(item)
  }

  remove(id) {
    const item = this.items.find(i => i.id === id)
    if (!item) return
    if (item.preview) URL.revokeObjectURL(item.preview)
    this.items = this.items.filter(i => i !== item)
    this.list?.querySelector(`[data-upload-id="${item.id}"]`)?.remove()
    this.onChange()
  }

  clear() {
    this.items.forEach(i => i.preview && URL.revokeObjectURL(i.preview))
    this.items = []
    if (this.list) this.list.innerHTML = ""
    this.onChange()
  }

  render(item) {
    if (!this.list) return
    let row = this.list.querySelector(`[data-upload-id="${item.id}"]`)
    if (!row) {
      row = document.createElement("li")
      row.className = "rq-item"
      row.dataset.uploadId = item.id
      this.list.appendChild(row)
    }
    row.dataset.state = item.state
    const kind = item.file.type === "application/pdf" ? "PDF" : item.file.type.startsWith("image/") ? "Photo" : "File"
    const thumb = item.preview ? `<img src="${item.preview}" alt="">` : `<span class="rq-kind">${kind}</span>`
    const pct = Math.round((item.progress || 0) * 100)
    const status = item.state === "uploading" ? `Uploading… ${pct}%` : item.state === "done" ? "Uploaded" : esc(item.message)
    row.innerHTML = `
      <span class="rq-th">${thumb}</span>
      <span class="rq-bd">
        <span class="rq-name">${esc(item.file.name || "Receipt")}</span>
        <span class="rq-msg" ${item.state === "failed" ? 'role="alert"' : ""}>${status}</span>
        ${item.state === "uploading" ? `<progress max="100" value="${pct}" aria-label="Upload progress"></progress>` : ""}
      </span>
      ${item.state === "failed" && !item.fatal ? `<button type="button" class="btn sm" data-action="${this.actionPrefix}#retry" data-upload-id="${item.id}">Retry</button>` : ""}
      <button type="button" class="rq-x" data-action="${this.actionPrefix}#remove" data-upload-id="${item.id}" aria-label="Remove ${esc(item.file.name || "file")}">×</button>`
  }
}
