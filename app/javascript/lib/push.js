// Web push on this browser, shared by Settings > This device (push
// controller) and the asks that appear where a notification would have
// helped (push-ask controller).

export function supported() {
  return "serviceWorker" in navigator && "PushManager" in window && "Notification" in window
}

// An iPhone or iPad in a browser tab: iOS only allows push for the app on
// the Home Screen, so the right next step is Install, not a permission prompt.
export function needsInstall() {
  const apple = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1)
  const standalone = window.matchMedia("(display-mode: standalone)").matches || navigator.standalone === true
  return apple && !standalone
}

export async function currentSubscription() {
  if (!supported()) return null
  try {
    const registration = await navigator.serviceWorker.ready
    return await registration.pushManager.getSubscription()
  } catch {
    return null
  }
}

// Asks for permission (call it from a tap only) and saves the subscription.
// Resolves to "granted", "denied" or "default"; throws if saving failed.
export async function subscribe(publicKey, url) {
  const permission = await Notification.requestPermission()
  if (permission !== "granted") return permission
  const registration = await navigator.serviceWorker.ready
  const subscription = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: decode(publicKey) })
  const response = await fetch(url, { method: "POST", headers: headers(), body: JSON.stringify(subscription.toJSON()) })
  if (!response.ok) throw new Error(response.status)
  return permission
}

export function headers() {
  return {
    "Content-Type": "application/json",
    "Accept": "application/json",
    "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content
  }
}

// The VAPID public key is base64url; PushManager wants raw bytes.
function decode(base64) {
  const padded = (base64 + "=".repeat((4 - base64.length % 4) % 4)).replace(/-/g, "+").replace(/_/g, "/")
  const raw = atob(padded)
  return Uint8Array.from([ ...raw ].map((char) => char.charCodeAt(0)))
}
