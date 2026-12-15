import { Controller } from "@hotwired/stimulus"

// Settings > Notifications > This device: one switch that shows the real
// state of web push on this browser. On connect it reads the permission and
// the existing subscription; turning it on asks for permission (only after
// the tap, never on page load) and sends the subscription to the server;
// turning it off unsubscribes and tells the server to forget the endpoint,
// so a shared phone can stop the previous person's notifications.
export default class extends Controller {
  static values = { publicKey: String, subscribeUrl: String, unsubscribeUrl: String }
  static targets = [ "toggle", "status", "hint" ]

  async connect() {
    if (!this.supported()) {
      return this.lock("This browser can't show notifications. Install Dura to your home screen first.")
    }
    if (Notification.permission === "denied") {
      return this.lock("Blocked in your browser's settings. Allow notifications for Dura there, then come back.")
    }
    try {
      const registration = await navigator.serviceWorker.ready
      const subscription = await registration.pushManager.getSubscription()
      this.toggleTarget.checked = Boolean(subscription) && Notification.permission === "granted"
    } catch {
      this.toggleTarget.checked = false
    }
    this.toggleTarget.disabled = false
  }

  toggle() {
    return this.toggleTarget.checked ? this.enable() : this.disable()
  }

  async enable() {
    this.busy(true)
    const permission = await Notification.requestPermission()
    if (permission !== "granted") {
      this.toggleTarget.checked = false
      this.busy(false)
      if (permission === "denied") return this.lock("Blocked in your browser's settings. Allow notifications for Dura there, then come back.")
      return this.say("Notifications stayed off.", false)
    }
    try {
      const registration = await navigator.serviceWorker.ready
      const subscription = await registration.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: this.decode(this.publicKeyValue)
      })
      const response = await fetch(this.subscribeUrlValue, {
        method: "POST", headers: this.headers(), body: JSON.stringify(subscription.toJSON())
      })
      if (!response.ok) throw new Error(response.status)
      this.say("Saved. Notifications are on for this device.")
    } catch {
      this.toggleTarget.checked = false
      this.say("Couldn't turn notifications on. Try again.", false)
    }
    this.busy(false)
  }

  async disable() {
    this.busy(true)
    try {
      const registration = await navigator.serviceWorker.ready
      const subscription = await registration.pushManager.getSubscription()
      if (subscription) {
        const endpoint = subscription.endpoint
        await subscription.unsubscribe()
        await fetch(this.unsubscribeUrlValue, { method: "DELETE", headers: this.headers(), body: JSON.stringify({ endpoint }) })
      }
      this.say("Saved. Notifications are off for this device.")
    } catch {
      this.toggleTarget.checked = true
      this.say("Couldn't turn notifications off. Try again.", false)
    }
    this.busy(false)
  }

  supported() {
    return "serviceWorker" in navigator && "PushManager" in window && "Notification" in window
  }

  lock(text) {
    this.toggleTarget.checked = false
    this.toggleTarget.disabled = true
    if (this.hasHintTarget) this.hintTarget.textContent = text
  }

  busy(on) {
    this.toggleTarget.disabled = on
    this.element.setAttribute("aria-busy", String(on))
  }

  say(text, ok = true) {
    const line = document.createElement("span")
    line.className = ok ? "saved" : "err"
    line.textContent = text
    this.statusTarget.replaceChildren(line)
  }

  headers() {
    return {
      "Content-Type": "application/json",
      "Accept": "application/json",
      "X-CSRF-Token": document.querySelector("meta[name=csrf-token]").content
    }
  }

  // The VAPID public key is base64url; PushManager wants raw bytes.
  decode(base64) {
    const padded = (base64 + "=".repeat((4 - base64.length % 4) % 4)).replace(/-/g, "+").replace(/_/g, "/")
    const raw = atob(padded)
    return Uint8Array.from([ ...raw ].map((char) => char.charCodeAt(0)))
  }
}
