import { Controller } from "@hotwired/stimulus"
import { canPrompt, installed, isIOS, prompt } from "lib/install"
import { toast } from "lib/fx"

// One controller for every install control:
// - card (on the table): a dismissible "Put Dura on your home screen" card.
//   Hidden until the browser can install, or on an iPhone, and not for 30
//   days after "Not now".
// - panel (Settings, landing and guide footers): always available; shows the
//   button, the iPhone steps, generic browser steps, or "installed".
//
// Targets: action (the Install button), ios (iPhone steps), other (generic
// steps), done (already installed). Everything starts hidden in the HTML.
const SNOOZE_KEY = "dura:install-snoozed-until"
const SNOOZE_DAYS = 30

export default class extends Controller {
  static targets = [ "action", "ios", "other", "done" ]
  static values = { mode: { type: String, default: "panel" } }

  connect() {
    this.refresh = this.refresh.bind(this)
    this.onInstalled = this.onInstalled.bind(this)
    document.addEventListener("dura:installable", this.refresh)
    document.addEventListener("dura:installed", this.onInstalled)
    this.refresh()
  }

  disconnect() {
    document.removeEventListener("dura:installable", this.refresh)
    document.removeEventListener("dura:installed", this.onInstalled)
  }

  refresh() {
    const state = this.state()
    if (this.modeValue === "card") {
      this.element.hidden = !(state === "prompt" || state === "ios") || this.snoozed()
    } else {
      this.element.hidden = false
    }
    this.show(this.actionTargets, state === "prompt" || state === "ios")
    this.show(this.doneTargets, state === "installed")
    this.show(this.otherTargets, state === "other")
    if (state !== "ios") this.show(this.iosTargets, false)
  }

  // "prompt" (browser can install), "ios" (Share sheet steps), "installed", or "other".
  state() {
    if (installed()) return "installed"
    if (isIOS()) return "ios" // Safari and Chrome on iOS: only the Share sheet can install
    if (canPrompt()) return "prompt"
    return "other"
  }

  async install() {
    if (isIOS()) {
      this.iosTargets.forEach((el) => { el.hidden = !el.hidden })
      this.actionTargets.forEach((el) => el.setAttribute("aria-expanded", String(!this.iosTargets[0]?.hidden)))
      return
    }
    const outcome = await prompt()
    if (outcome === "dismissed" && this.modeValue === "card") this.snooze()
    this.refresh()
  }

  later() {
    this.snooze()
    this.element.hidden = true
  }

  onInstalled() {
    if (this.modeValue === "card") this.element.hidden = true
    else this.refresh()
    if (this.modeValue === "card" || this.element.dataset.announce === "true") toast("Dura is on your home screen.")
  }

  snooze() {
    try {
      localStorage.setItem(SNOOZE_KEY, String(Date.now() + SNOOZE_DAYS * 864e5))
    } catch {
      // Private mode: the card simply comes back next visit.
    }
  }

  snoozed() {
    try {
      return Number(localStorage.getItem(SNOOZE_KEY) || 0) > Date.now()
    } catch {
      return false
    }
  }

  show(elements, visible) {
    elements.forEach((el) => { el.hidden = !visible })
  }
}
