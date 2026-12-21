import { Controller } from "@hotwired/stimulus"
import { supported, needsInstall, currentSubscription, subscribe } from "lib/push"

// "Tell me when it is answered": a card that offers notifications at a
// moment they would help. It stays hidden unless this browser can still be
// asked, and "Not now" puts that ask away for good on this device. The
// browser's own prompt only ever follows the tap on "Turn on".
export default class extends Controller {
  static values = { context: String, publicKey: String, subscribeUrl: String }
  static targets = [ "body", "install", "installLink", "on", "status" ]

  async connect() {
    if (this.dismissed()) return
    if (needsInstall()) {
      this.bodyTarget.hidden = true
      this.installTarget.hidden = false
      this.onTarget.hidden = true
      this.installLinkTarget.hidden = false
      this.element.hidden = false
      return
    }
    if (!supported() || Notification.permission !== "default") return
    if (await currentSubscription()) return
    this.element.hidden = false
  }

  async enable() {
    this.onTarget.disabled = true
    try {
      const permission = await subscribe(this.publicKeyValue, this.subscribeUrlValue)
      if (permission === "granted") {
        this.say("Notifications are on for this device.")
        setTimeout(() => { this.element.hidden = true }, 2500)
      } else {
        this.element.hidden = true
      }
    } catch {
      this.onTarget.disabled = false
      this.say("Couldn't turn notifications on. Try again.", false)
    }
  }

  dismiss() {
    try { localStorage.setItem(this.key(), "1") } catch {}
    this.element.hidden = true
  }

  dismissed() {
    try { return localStorage.getItem(this.key()) === "1" } catch { return false }
  }

  key() { return `dura-push-ask-${this.contextValue}` }

  say(text, ok = true) {
    const line = document.createElement("span")
    line.className = ok ? "saved" : "err"
    line.textContent = text
    this.statusTarget.replaceChildren(line)
  }
}
