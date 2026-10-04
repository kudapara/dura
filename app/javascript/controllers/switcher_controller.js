import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  go(event) {
    const form = event.target.closest("form")
    form.action = event.target.selectedOptions[0].dataset.url
    form.requestSubmit()
  }
}
