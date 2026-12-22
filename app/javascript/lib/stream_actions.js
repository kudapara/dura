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

// A notification for this person arrived or changed (Notifications::Live, on
// the per-person stream in the layout). The bell follows it on every page.
// If the person is looking at the app, the toast is their notification: the
// page says so ("seen") and the server sends no push. A page in a background
// tab stays quiet and lets the push do its job.
StreamActions.notification = function () {
  // The number is what waits on the person; with none, a dot for anything new.
  const count = Number(this.getAttribute("data-count") || 0)
  const unread = this.getAttribute("data-unread") === "true"
  document.querySelectorAll("[data-bell-count]").forEach((badge) => {
    badge.textContent = count > 0 ? String(count) : ""
    badge.hidden = count === 0 && !unread
    badge.toggleAttribute("data-dot", count === 0 && unread)
    const bell = badge.closest(".bell")
    const name = count > 0 ? `Notifications, ${count} waiting for you` : unread ? "Notifications, something new" : "Notifications"
    if (bell) bell.setAttribute("aria-label", name)
  })
  if ("setAppBadge" in navigator) (count > 0 ? navigator.setAppBadge(count) : navigator.clearAppBadge()).catch(() => {})
  if (document.visibilityState !== "visible") return

  const message = this.getAttribute("data-message")
  const path = this.getAttribute("data-path")
  if (message) toast(message, path ? { action: { label: "Open", href: path } } : {})
  const seenUrl = this.getAttribute("data-seen-url")
  const token = document.querySelector("meta[name=csrf-token]")?.content
  if (seenUrl) fetch(seenUrl, { method: "POST", headers: { "X-CSRF-Token": token }, credentials: "same-origin" }).catch(() => {})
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
