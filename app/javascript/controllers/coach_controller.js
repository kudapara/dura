import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "input", "form", "thread" ]

  connect() { this.scroll() }

  ask({ params: { prompt } }) {
    this.inputTarget.value = prompt
    this.formTarget.requestSubmit()
  }

  submitted() {
    this.inputTarget.value = ""
    setTimeout(() => this.scroll(), 50)
  }

  scroll() {
    window.scrollTo({ top: document.body.scrollHeight, behavior: "smooth" })
  }
}
