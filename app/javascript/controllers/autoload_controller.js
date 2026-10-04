import { Controller } from "@hotwired/stimulus"

// Opens a sheet on load (e.g. Cash in right after onboarding).
export default class extends Controller {
  static values = { url: String }

  connect() {
    const frame = document.getElementById("sheet")
    if (frame) setTimeout(() => { frame.src = this.urlValue }, 400)
    this.element.remove()
  }
}
