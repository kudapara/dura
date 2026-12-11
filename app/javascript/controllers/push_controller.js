import { Controller } from "@hotwired/stimulus"

// Turns on web push for this PWA install. The notification permission prompt
// only appears after the person taps the button (never on page load), and the
// subscription is sent to the server with the signed-in session.
export default class extends Controller {
  static values = { publicKey: String, subscribeUrl: String }
  static targets = [ "button", "status" ]

  async enable() {
    if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
      return this.say("This browser can't show notifications. Install Dura to your home screen first.")
    }

    const permission = await Notification.requestPermission()
    if (permission !== "granted") return this.say("Notifications stayed off. You can allow them in your browser settings.")

    try {
      const registration = await navigator.serviceWorker.ready
      const subscription = await registration.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: this.decode(this.publicKeyValue)
      })
      const response = await fetch(this.subscribeUrlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Accept": "application/json",
          "X-CSRF-Token": document.querySelector("meta[name=csrf-token]").content
        },
        body: JSON.stringify(subscription.toJSON())
      })
      if (!response.ok) throw new Error(response.status)
      this.say("Notifications are on for this device.")
      this.buttonTarget.disabled = true
    } catch {
      this.say("Couldn't turn notifications on. Try again.")
    }
  }

  say(text) {
    this.statusTarget.hidden = false
    this.statusTarget.textContent = text
  }

  // The VAPID public key is base64url; PushManager wants raw bytes.
  decode(base64) {
    const padded = (base64 + "=".repeat((4 - base64.length % 4) % 4)).replace(/-/g, "+").replace(/_/g, "/")
    const raw = atob(padded)
    return Uint8Array.from([ ...raw ].map((char) => char.charCodeAt(0)))
  }
}
