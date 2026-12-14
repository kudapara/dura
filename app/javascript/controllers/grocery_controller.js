import { Controller } from "@hotwired/stimulus"

// A shopping list is broadcast as the same HTML to every member, so "You're
// getting this" and the Unclaim button are switched on here, in the browser,
// for items the signed-in member claimed (data-claimed-by-id).
export default class extends Controller {
  static targets = [ "item" ]

  itemTargetConnected(item) {
    const me = document.querySelector('meta[name="current-user-id"]')?.content
    item.toggleAttribute("data-mine", Boolean(me) && item.dataset.claimedById === me)
  }
}
