import { Turbo } from "@hotwired/turbo-rails"
import { sfx } from "controllers/sound_controller"
import { toast, confetti, runEffects } from "lib/fx"

const { StreamActions } = Turbo

const currentUserId = () => document.querySelector('meta[name="current-user-id"]')?.content

// Effects for the acting user after a ledger write (fly bill, cha-ching, …).
StreamActions.effects = function () {
  try { runEffects(JSON.parse(this.getAttribute("data-effects") || "[]")) } catch (e) {}
}

// "Tafadzwa added a spend": suppressed for the user who made the change.
StreamActions.partner_toast = function () {
  if (this.getAttribute("data-actor-id") === currentUserId()) return
  toast(this.getAttribute("data-message"))
}

StreamActions.stamp_awarded = function () {
  // The sticker card already celebrated on this screen a moment ago.
  const justCelebrated = Date.now() - Number(document.body.dataset.stickerCelebrated || 0) < 15000
  setTimeout(() => {
    if (!justCelebrated) { sfx("fanfare"); confetti(90) }
    toast(`${this.getAttribute("data-emoji")} Stamp earned: ${this.getAttribute("data-name")}`)
  }, 700)
}

StreamActions.milestone_reached = function () {
  const threshold = Number(this.getAttribute("data-threshold"))
  setTimeout(() => {
    sfx("oink"); confetti(threshold === 100 ? 220 : 70)
    toast(this.getAttribute("data-message"))
  }, 800)
}

StreamActions.close_sheet = function () {
  document.dispatchEvent(new CustomEvent("sheet:close"))
}
