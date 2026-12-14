import { Controller } from "@hotwired/stimulus"
import { sfx } from "controllers/sound_controller"
import { confetti } from "lib/fx"

// The "Table ready" sticker slaps onto the card the first time the person
// actually sees it (they may have earned it on another screen).
export default class extends Controller {
  static values = { key: String }

  connect() {
    let seen = false
    try { seen = localStorage.getItem(this.keyValue) === "1" } catch {}
    if (seen) return
    try { localStorage.setItem(this.keyValue, "1") } catch {}
    this.element.classList.add("slap")
    document.body.dataset.stickerCelebrated = String(Date.now())
    setTimeout(() => { sfx("fanfare"); confetti(140, this.element) }, 250)
  }
}
