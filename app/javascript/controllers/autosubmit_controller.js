import { Controller } from "@hotwired/stimulus"

// Submits its form on change. A control without a name (a per-device
// setting such as the sound volume) is not part of the form: skip it.
export default class extends Controller {
  submit(event) {
    if (event?.target && "name" in event.target && !event.target.name) return
    this.element.requestSubmit()
  }
}
