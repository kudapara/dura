import { Controller } from "@hotwired/stimulus"

// A shopping list is broadcast as the same HTML to every member, so "You're
// getting this" and the Unclaim button are switched on here, in the browser,
// for items the signed-in member claimed (data-claimed-by-id).
//
// Ticking answers at once: the circle fills and the name is struck through
// while the request goes; the server's re-render then moves the row to the
// trolley. If the request fails the row goes back as it was.
export default class extends Controller {
  static targets = [ "item" ]

  itemTargetConnected(item) {
    const me = document.querySelector('meta[name="current-user-id"]')?.content
    item.toggleAttribute("data-mine", Boolean(me) && item.dataset.claimedById === me)
  }

  tick(event) {
    const row = event.target.closest("[data-shopping-item]")
    if (!row) return
    const cls = row.classList.contains("ticked") ? "is-unticking" : "is-ticking"
    row.classList.add(cls)
    navigator.vibrate?.(8)
    const undo = (e) => { if (!e.detail.success) row.classList.remove(cls) }
    event.target.addEventListener("turbo:submit-end", undo, { once: true })
  }
}
