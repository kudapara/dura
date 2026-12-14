import { Controller } from "@hotwired/stimulus"
import { play } from "lib/sound"
import { haptic } from "lib/haptics"
import { celebrate } from "lib/motion"

// The "Table ready" sticker slaps onto the card the first time the person
// actually sees it (they may have earned it on another screen): the goal cue,
// a check that draws itself and a short burst near the card.
export default class extends Controller {
  static values = { key: String }

  connect() {
    let seen = false
    try { seen = localStorage.getItem(this.keyValue) === "1" } catch {}
    if (seen) return
    try { localStorage.setItem(this.keyValue, "1") } catch {}
    this.element.classList.add("slap")
    document.body.dataset.stickerCelebrated = String(Date.now())
    setTimeout(() => { play("goal"); haptic("goal"); celebrate({ near: this.element, burst: true }) }, 250)
  }
}
