import { Controller } from "@hotwired/stimulus"
import { play, unlock, soundEnabled, setSoundEnabled, volume, setVolume } from "lib/sound"
import { haptic } from "lib/haptics"
import { roll, fill, enter, stagger, highlight, shake, celebrate, travel, animate, reduced } from "lib/motion"
import { toast } from "lib/fx"

// /styleguide#motion: replay every animation, play every cue with its haptic.
// Saves nothing: the sound switch rewrites this page's meta only.
export default class extends Controller {
  static targets = [ "sound", "volume", "reduced", "enter", "leave", "stagger", "highlight", "roll", "fill",
    "from", "to", "shake", "busy", "check", "celebrate", "goal", "skeleton" ]

  connect() {
    this.soundTarget.checked = soundEnabled()
    this.volumeTarget.value = volume()
    this.reducedTarget.checked = document.documentElement.dataset.motion === "reduced"
    this.rollValues = [ 128450, 113250, 146000, 9875 ]
    this.fillValues = [ 72, 18, 55, 40 ]
  }

  disconnect() {
    clearTimeout(this.busyTimer)
  }

  toggleSound({ target }) {
    setSoundEnabled(target.checked)
    if (target.checked) { unlock(); play("drop") }
  }

  volume({ target }) {
    setVolume(target.value)
    play("tap")
  }

  toggleReduced({ target }) {
    if (target.checked) document.documentElement.dataset.motion = "reduced"
    else delete document.documentElement.dataset.motion
  }

  cue({ params: { name } }) {
    unlock()
    if (!soundEnabled()) toast("Sound is off. Turn on “Sound on this page” to hear it.")
    play(name, name === "move" ? { from: -0.7, to: 0.7 } : {})
    haptic(name)
  }

  replay({ params: { demo } }) {
    const fn = this[`demo_${demo}`]
    if (fn) fn.call(this)
  }

  demo_enter() { enter(this.enterTarget) }

  demo_leave() {
    const el = this.leaveTarget
    const anim = animate(el, [ { opacity: 1, transform: "none" }, { opacity: 0, transform: `translateY(${reduced() ? 0 : 4}px) scale(${reduced() ? 1 : 0.98})` } ], { d: "--d-2", ease: "in", fill: "forwards" })
    anim?.finished.then(() => setTimeout(() => { anim.cancel(); enter(el) }, 500))
  }

  demo_stagger() { stagger(this.staggerTarget.children) }

  demo_highlight() { highlight(this.highlightTarget) }

  demo_roll() {
    const el = this.rollTarget
    const from = el.textContent
    const next = this.rollValues.shift(); this.rollValues.push(next)
    el.textContent = "$" + (next / 100).toLocaleString("en-US", { minimumFractionDigits: 2 })
    roll(el, from)
    highlight(el)
  }

  demo_fill() {
    const el = this.fillTarget
    const track = el.parentElement.getBoundingClientRect().width
    const old = el.getBoundingClientRect().width / track
    const next = this.fillValues.shift(); this.fillValues.push(next)
    el.style.width = next + "%"
    fill(el, old)
  }

  demo_move() {
    const a = this.fromTarget.querySelector(".dot").getBoundingClientRect()
    const b = this.toTarget.querySelector(".dot").getBoundingClientRect()
    play("move", { from: -0.6, to: 0.6 })
    travel(a, b, { onLand: () => { haptic("move"); highlight(this.toTarget) } })
  }

  demo_shake() {
    const el = this.shakeTarget
    el.setAttribute("aria-invalid", "true")
    play("nope"); haptic("nope")
    shake(el)
    setTimeout(() => el.removeAttribute("aria-invalid"), 1200)
  }

  demo_busy() {
    const b = this.busyTarget
    clearTimeout(this.busyTimer)
    delete b.dataset.done
    b.dataset.busy = ""
    b.setAttribute("aria-busy", "true")
    this.busyTimer = setTimeout(() => {
      delete b.dataset.busy
      b.removeAttribute("aria-busy")
      b.dataset.done = ""
      play("spend"); haptic("spend")
      this.busyTimer = setTimeout(() => delete b.dataset.done, 900)
    }, 1200)
  }

  demo_check() {
    const path = this.checkTarget.querySelector("path")
    path.style.animation = "none"
    requestAnimationFrame(() => { path.style.animation = "" })
  }

  demo_celebrate() {
    play("goal"); haptic("goal")
    celebrate({ near: this.celebrateTarget })
  }

  demo_goal() {
    play("goal"); haptic("goal")
    celebrate({ near: this.goalTarget, burst: true })
  }

  demo_toast() {
    toast("Spent $12 from Groceries", { action: { label: "Undo", onClick: () => toast("Undone. Groceries has $86.") } })
  }

  demo_skeleton() {
    this.skeletonTarget.querySelectorAll(".m-skeleton").forEach(el => {
      el.classList.remove("m-skeleton")
      requestAnimationFrame(() => el.classList.add("m-skeleton"))
    })
  }
}
