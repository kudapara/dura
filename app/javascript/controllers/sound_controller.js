import { Controller } from "@hotwired/stimulus"
import { play, unlock, listenForGestures, soundEnabled, setSoundEnabled, volume, setVolume, CUES, ALIASES } from "lib/sound"
import { haptic } from "lib/haptics"

// The sound preference and the cues, for templates. The engine is lib/sound.js.
// The preference is per user (users.sound_enabled), mirrored in
// <meta name="sound-enabled">, which every cue reads live.
//
//   data-action="sound#play" data-sound-name-param="tap"   a cue and its haptic
//   data-action="sound#toggle"                              the menu's quick toggle (saves)
//   data-action="sound#set"                                 a checkbox the form saves
//   data-action="input->sound#volume"                       a range input, 0 to 1

// Old imports keep working: sfx("chaching") plays the cue that replaced it.
export function sfx(name, options) { return play(name, options) }
export function warmUp() { unlock() }
export const SFX = Object.fromEntries(
  [ ...Object.keys(CUES), ...Object.keys(ALIASES) ].map(name => [ name, (options) => play(name, options) ])
)

export default class extends Controller {
  static targets = [ "toggle", "state", "volume" ]
  static values = { url: String }

  connect() {
    listenForGestures()
    this.sync = () => this.render()
    document.addEventListener("sound:change", this.sync)
    document.addEventListener("turbo:morph", this.sync)
    document.addEventListener("turbo:load", this.sync)
    this.render()
  }

  disconnect() {
    document.removeEventListener("sound:change", this.sync)
    document.removeEventListener("turbo:morph", this.sync)
    document.removeEventListener("turbo:load", this.sync)
  }

  play({ params: { name } }) {
    unlock()
    play(name)
    haptic(name)
  }

  async toggle() {
    const was = soundEnabled()
    this.apply(!was)
    const token = document.querySelector('meta[name="csrf-token"]')?.content
    const body = new FormData()
    body.append("user[sound_enabled]", was ? "0" : "1")
    try {
      const response = await fetch(this.urlValue, { method: "PATCH", body, headers: { "X-CSRF-Token": token, Accept: "application/json" } })
      if (!response.ok) throw new Error(response.statusText)
    } catch (e) {
      // The server did not save it: say so by putting the switch back.
      this.apply(was, { preview: false })
    }
  }

  // Settings > Appearance switch: the form saves it, this only applies it.
  set({ target }) { this.apply(target.checked) }

  volume({ target }) {
    setVolume(target.value)
    play("tap")
  }

  apply(on, { preview = true } = {}) {
    setSoundEnabled(on)
    if (on && preview) { unlock(); play("drop"); haptic("tap") }
  }

  // A fixed label ("Sound") with aria-pressed carrying the state: no
  // "Sound off, pressed" double negative.
  render() {
    const on = soundEnabled()
    this.toggleTargets.forEach(t => t.setAttribute(t.getAttribute("role") === "menuitemcheckbox" ? "aria-checked" : "aria-pressed", on))
    this.stateTargets.forEach(t => { t.textContent = on ? "On" : "Off" })
    this.volumeTargets.forEach(t => { t.value = volume(); t.disabled = !on })
  }
}
