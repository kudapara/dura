import { Controller } from "@hotwired/stimulus"

// Inline validation for short forms (sign in, sign up, password reset). Each
// field says what is wrong in words under itself, once the person leaves it or
// tries to send the form; the first wrong field takes focus. The server checks
// everything again. Errors live in #<input id>-error (aria-describedby).
//
//   <form data-controller="validate" data-action="submit->validate#submit focusout->validate#leave input->validate#fix" novalidate>
export default class extends Controller {
  connect() { this.element.noValidate = true }

  submit(event) {
    const bad = this.fields().filter((field) => !this.check(field))
    if (bad.length) {
      event.preventDefault()
      event.stopImmediatePropagation()
      bad[0].focus()
    }
  }

  leave({ target }) {
    if (this.isField(target) && target.value !== "") this.check(target)
  }

  // Once a field is marked wrong, it clears as soon as it becomes right.
  fix({ target }) {
    if (this.isField(target) && target.getAttribute("aria-invalid") === "true") this.check(target)
  }

  check(field) {
    const message = this.message(field)
    const slot = document.getElementById(`${field.id}-error`)
    if (message) {
      field.setAttribute("aria-invalid", "true")
      if (slot) slot.textContent = message
      return false
    }
    field.removeAttribute("aria-invalid")
    if (slot) slot.replaceChildren()
    return true
  }

  message(field) {
    const v = field.validity
    if (v.valid) return null
    const label = field.dataset.validateLabel || "this"
    if (v.valueMissing) return `Enter your ${label}.`
    if (v.typeMismatch && field.type === "email") return "That doesn't look like an email address. Check for a missing @ or dot."
    if (v.tooShort) return `Use at least ${field.minLength} characters. That's ${field.value.length}.`
    if (v.tooLong) return `Use at most ${field.maxLength} characters.`
    if (v.patternMismatch) return field.title || `Check your ${label}.`
    return field.validationMessage
  }

  fields() { return [ ...this.element.elements ].filter((el) => this.isField(el)) }

  isField(el) { return el instanceof HTMLInputElement && el.willValidate && el.type !== "hidden" && el.type !== "submit" }
}
