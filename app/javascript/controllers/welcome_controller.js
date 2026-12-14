import { Controller } from "@hotwired/stimulus"

// First-visit spotlight tour. A dimmed backdrop with a cut-out around the
// highlighted part of the table and a small card that explains it. Skippable
// at any point (Skip, Escape); either way it is marked seen and never repeats.
export default class extends Controller {
  static values = { steps: Array, seenUrl: String, cashInUrl: String }

  connect() {
    this.steps = this.stepsValue.filter(s => !s.target || visible(s.target))
    if (this.steps.length === 0 || document.querySelector(".tour-overlay")) return
    this.index = 0
    this.reduced = matchMedia("(prefers-reduced-motion:reduce)").matches
    this.onKey = this.onKey.bind(this)
    this.onResize = () => this.place()
    setTimeout(() => this.open(), 350)
  }

  disconnect() {
    this.teardown()
  }

  open() {
    this.returnFocus = document.activeElement
    this.overlay = document.createElement("div")
    this.overlay.className = "tour-overlay"
    this.overlay.innerHTML = `
      <div class="tour-hole" aria-hidden="true"></div>
      <div class="tour-pop" role="dialog" aria-modal="true" aria-labelledby="tour-pop-title" aria-describedby="tour-pop-body">
        <p class="tour-step-n" aria-live="polite"></p>
        <h2 id="tour-pop-title"></h2>
        <p id="tour-pop-body"></p>
        <div class="tour-pop-acts">
          <button type="button" class="tour-skip">Skip</button>
          <span class="tour-dots" aria-hidden="true"></span>
          <button type="button" class="tour-back btn">Back</button>
          <button type="button" class="tour-next btn pri">Next</button>
        </div>
      </div>`
    document.body.appendChild(this.overlay)
    this.hole = this.overlay.querySelector(".tour-hole")
    this.pop = this.overlay.querySelector(".tour-pop")
    this.overlay.querySelector(".tour-skip").addEventListener("click", () => this.finish())
    this.overlay.querySelector(".tour-back").addEventListener("click", () => this.go(this.index - 1))
    this.overlay.querySelector(".tour-next").addEventListener("click", () => this.next())
    this.pop.querySelector(".tour-dots").innerHTML = this.steps.map(() => "<i></i>").join("")
    document.addEventListener("keydown", this.onKey)
    addEventListener("resize", this.onResize)
    document.body.classList.add("touring")
    this.go(0)
  }

  next() {
    if (this.index < this.steps.length - 1) return this.go(this.index + 1)
    this.finish()
    if (this.step.last) {
      const frame = document.getElementById("sheet")
      if (frame) frame.src = this.cashInUrlValue
    }
  }

  go(i) {
    this.index = Math.max(0, Math.min(i, this.steps.length - 1))
    this.step = this.steps[this.index]
    const s = this.step
    this.pop.querySelector(".tour-step-n").textContent = `${this.index + 1} of ${this.steps.length}`
    this.pop.querySelector("h2").textContent = s.title
    this.pop.querySelector("#tour-pop-body").textContent = s.body
    this.pop.querySelector(".tour-back").hidden = this.index === 0
    this.pop.querySelector(".tour-skip").hidden = this.index === this.steps.length - 1
    const nextBtn = this.pop.querySelector(".tour-next")
    nextBtn.textContent = s.cta || (this.index === this.steps.length - 1 ? "Done" : "Next")
    this.pop.querySelectorAll(".tour-dots i").forEach((d, n) => d.classList.toggle("on", n === this.index))

    this.target = s.target ? visible(s.target) : null
    if (this.target) {
      const r = this.target.getBoundingClientRect()
      const fixed = getComputedStyle(this.target.closest(".tabbar, .rail") || this.target).position === "fixed"
      if (!fixed && (r.top < 70 || r.bottom > innerHeight - 220)) {
        this.target.scrollIntoView({ block: "center", behavior: this.reduced ? "auto" : "smooth" })
        setTimeout(() => this.place(), this.reduced ? 0 : 380)
      }
    }
    this.place()
    nextBtn.focus({ preventScroll: true })
  }

  place() {
    if (!this.overlay) return
    const pad = 6
    if (!this.target) {
      this.overlay.classList.add("centered")
      this.hole.style.cssText = ""
      this.pop.style.cssText = ""
      return
    }
    this.overlay.classList.remove("centered")
    const r = this.target.getBoundingClientRect()
    Object.assign(this.hole.style, {
      left: `${r.left - pad}px`, top: `${r.top - pad}px`,
      width: `${r.width + pad * 2}px`, height: `${r.height + pad * 2}px`
    })
    const popH = this.pop.offsetHeight
    const margin = 14
    const below = r.bottom + pad + margin
    const top = below + popH <= innerHeight - 8 ? below : Math.max(8, r.top - pad - margin - popH)
    const width = Math.min(360, innerWidth - 24)
    const left = Math.min(Math.max(12, r.left + r.width / 2 - width / 2), innerWidth - width - 12)
    Object.assign(this.pop.style, { top: `${top}px`, left: `${left}px`, width: `${width}px` })
  }

  onKey(event) {
    if (event.key === "Escape") { event.preventDefault(); this.finish() }
    if (event.key === "Tab") {
      const els = [...this.pop.querySelectorAll("button:not([hidden])")]
      const first = els[0], last = els[els.length - 1]
      if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus() }
      else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus() }
    }
  }

  finish() {
    this.teardown()
    const token = document.querySelector('meta[name="csrf-token"]')?.content
    fetch(this.seenUrlValue, { method: "POST", headers: { "X-CSRF-Token": token }, credentials: "same-origin" })
    this.returnFocus?.focus?.({ preventScroll: true })
  }

  teardown() {
    document.removeEventListener("keydown", this.onKey)
    removeEventListener("resize", this.onResize)
    document.body.classList.remove("touring")
    this.overlay?.remove()
    this.overlay = null
  }
}

// The tab bar (phones) and the rail (desktop) carry the same tour targets;
// only one is on screen.
function visible(selector) {
  return [ ...document.querySelectorAll(selector) ].find(el => el.getClientRects().length > 0) || null
}
