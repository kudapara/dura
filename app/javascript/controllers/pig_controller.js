import { Controller } from "@hotwired/stimulus"
import { sfx } from "controllers/sound_controller"
import { wobble } from "lib/fx"

export default class extends Controller {
  poke() {
    wobble(this.element)
    sfx("oink")
  }
}
