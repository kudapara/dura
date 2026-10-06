// Install-to-home-screen support shared by every page.
//
// Chrome, Edge and Samsung Internet fire `beforeinstallprompt` once, often
// before Stimulus has connected anything, so it is caught here at boot and
// kept until an install control asks for it. Safari (iPhone and iPad) has no
// prompt API: there the controls show the Share > Add to Home Screen steps.

let deferred = null

window.addEventListener("beforeinstallprompt", (event) => {
  event.preventDefault()
  deferred = event
  document.dispatchEvent(new CustomEvent("dura:installable"))
})

window.addEventListener("appinstalled", () => {
  deferred = null
  document.dispatchEvent(new CustomEvent("dura:installed"))
})

export function installed() {
  return window.matchMedia("(display-mode: standalone)").matches ||
    window.matchMedia("(display-mode: window-controls-overlay)").matches ||
    window.navigator.standalone === true
}

export function canPrompt() {
  return deferred !== null
}

// iPhone, iPod and iPad (iPadOS reports itself as a Mac with touch).
export function isIOS() {
  const ua = window.navigator.userAgent
  return /iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && window.navigator.maxTouchPoints > 1)
}

// Resolves "accepted" or "dismissed"; null when there was nothing to show.
export async function prompt() {
  if (!deferred) return null
  const event = deferred
  deferred = null
  await event.prompt()
  const { outcome } = await event.userChoice
  return outcome
}

if ("serviceWorker" in navigator) {
  window.addEventListener("load", () => navigator.serviceWorker.register("/service-worker.js").catch(() => {}))
}
