import { Controller } from "@hotwired/stimulus"
import { sfx } from "controllers/sound_controller"

// Opening an envelope: flap animation + sound (prototype openEnvelope).
export default class extends Controller {
  connect() {
    this.timer = setTimeout(() => {
      this.element.classList.add("open")
      sfx("flap")
      this.paper = setTimeout(() => sfx("paper"), 350)
    }, 260)
  }

  disconnect() {
    clearTimeout(this.timer)
    clearTimeout(this.paper)
  }
}
