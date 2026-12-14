import { Turbo } from "@hotwired/turbo-rails"
import { play } from "lib/sound"
import { haptic } from "lib/haptics"
import { toast, runEffects } from "lib/fx"
import { celebrate } from "lib/motion"

const { StreamActions } = Turbo

const currentUserId = () => document.querySelector('meta[name="current-user-id"]')?.content

// Effects for the acting user after a ledger write (the dot, the cue, the toast).
StreamActions.effects = function () {
  try { runEffects(JSON.parse(this.getAttribute("data-effects") || "[]")) } catch (e) {}
}

// "Tafadzwa added a spend": suppressed for the user who made the change, and
// silent (another person's action should not make your phone chime).
StreamActions.partner_toast = function () {
  if (this.getAttribute("data-actor-id") === currentUserId()) return
  toast(this.getAttribute("data-message"))
}

StreamActions.stamp_awarded = function () {
  // The sticker card already celebrated on this screen a moment ago.
  const justCelebrated = Date.now() - Number(document.body.dataset.stickerCelebrated || 0) < 15000
  const name = this.getAttribute("data-name")
  setTimeout(() => {
    if (!justCelebrated) {
      play("goal"); haptic("goal")
      celebrate({ near: document.getElementById("stamps") })
    }
    toast(`Stamp earned: ${name}`)
  }, 700)
}

StreamActions.milestone_reached = function () {
  const threshold = Number(this.getAttribute("data-threshold"))
  const message = this.getAttribute("data-message")
  setTimeout(() => {
    play(threshold === 100 ? "goal" : "save"); haptic("goal")
    celebrate({ near: document.querySelector(".pigslot"), burst: threshold === 100 })
    toast(message)
  }, 800)
}

StreamActions.close_sheet = function () {
  document.dispatchEvent(new CustomEvent("sheet:close"))
}
