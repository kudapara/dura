import { Controller } from "@hotwired/stimulus"

// Turns web push on or off for this PWA install. The notification permission
// prompt only appears after the person taps the button (never on page load),
// and the subscription is sent to the server with the signed-in session.
export default class extends Controller {
  static values = { publicKey: String, subscribeUrl: String, unsubscribeUrl: String }
  static targets = [ "enableButton", "disableButton", "status" ]

  async enable() {
    if (!this.supported()) {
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
        headers: this.headers(),
        body: JSON.stringify(subscription.toJSON())
      })
      if (!response.ok) throw new Error(response.status)
      this.say("Notifications are on for this device.")
      this.enableButtonTarget.disabled = true
    } catch {
      this.say("Couldn't turn notifications on. Try again.")
    }
  }

  // The other half of enable(): a shared phone must be able to stop the
  // previous person's notifications, and the server forgets the endpoint.
  async disable() {
    if (!this.supported()) return this.say("This browser can't show notifications.")

    try {
      const registration = await navigator.serviceWorker.ready
      const subscription = await registration.pushManager.getSubscription()
      if (!subscription) return this.say("Notifications are already off on this device.")

      const endpoint = subscription.endpoint
      await subscription.unsubscribe()
      await fetch(this.unsubscribeUrlValue, {
        method: "DELETE",
        headers: this.headers(),
        body: JSON.stringify({ endpoint })
      })
      this.say("Notifications are off on this device.")
    } catch {
      this.say("Couldn't turn notifications off. Try again.")
    }
  }

  supported() {
    return "serviceWorker" in navigator && "PushManager" in window && "Notification" in window
  }

  headers() {
    return {
      "Content-Type": "application/json",
      "Accept": "application/json",
      "X-CSRF-Token": document.querySelector("meta[name=csrf-token]").content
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
