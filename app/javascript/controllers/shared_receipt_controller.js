import { Controller } from "@hotwired/stimulus"
import { toast } from "lib/fx"

// Receipts shared into Dura from another app (Photos, Files, email). The
// service worker parks the shared file in a cache and opens this page with
// ?shared=1; this picks it up and hands it to the scan controller's upload,
// so it is shrunk and sent exactly like a photo taken in the app.
export default class extends Controller {
  static outlets = [ "scan" ]

  async connect() {
    if (!new URLSearchParams(window.location.search).has("shared") || !("caches" in window)) return
    const cache = await caches.open("dura-share")
    const response = await cache.match("/share-receipt/file")
    await cache.delete("/share-receipt/file")
    window.history.replaceState(null, "", window.location.pathname)
    if (!response) {
      toast("That share didn't come through. Pick the receipt below.")
      return
    }
    const blob = await response.blob()
    const name = decodeURIComponent(response.headers.get("X-File-Name") || "receipt")
    this.file = new File([ blob ], name, { type: blob.type })
    if (this.hasScanOutlet) this.send()
  }

  // The scan form may connect after this controller; send once it does.
  scanOutletConnected() {
    if (this.file) this.send()
  }

  send() {
    const file = this.file
    this.file = null
    const input = this.scanOutlet.fileTarget
    const transfer = new DataTransfer()
    transfer.items.add(file)
    input.files = transfer.files
    this.scanOutlet.upload()
  }
}
