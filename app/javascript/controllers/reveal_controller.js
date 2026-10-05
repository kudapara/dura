import { Controller } from "@hotwired/stimulus"

// Landing page: reveal a section's content once, as it scrolls into view.
// Content is only hidden after this controller arms the section, so it stays
// visible without JavaScript, and reduced-motion users never get hidden content.
export default class extends Controller {
  connect() {
    if (matchMedia("(prefers-reduced-motion: reduce)").matches || !("IntersectionObserver" in window)) return
    this.element.dataset.armed = ""
    this.observer = new IntersectionObserver((entries) => {
      if (!entries.some((e) => e.isIntersecting)) return
      this.element.classList.add("is-in")
      this.observer.disconnect()
    }, { rootMargin: "0px 0px -18% 0px" })
    this.observer.observe(this.element)
  }

  disconnect() {
    this.observer?.disconnect()
  }
}
