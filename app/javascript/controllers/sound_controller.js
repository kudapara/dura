import { Controller } from "@hotwired/stimulus"

// Web Audio synth ported from the prototype. No audio files.
// The preference is per user (users.sound_enabled), mirrored in <meta name="sound-enabled">.
let AC = null
let enabled = document.querySelector('meta[name="sound-enabled"]')?.content !== "false"

function ac() {
  if (!AC) { try { AC = new (window.AudioContext || window.webkitAudioContext)() } catch (e) {} }
  if (AC && AC.state === "suspended") AC.resume()
  return AC
}

function tone(f, t0, dur, type = "sine", vol = .18, f2) {
  const a = ac(); if (!a || !enabled) return
  const o = a.createOscillator(), g = a.createGain()
  o.type = type
  o.frequency.setValueAtTime(f, a.currentTime + t0)
  if (f2) o.frequency.exponentialRampToValueAtTime(f2, a.currentTime + t0 + dur)
  g.gain.setValueAtTime(0, a.currentTime + t0)
  g.gain.linearRampToValueAtTime(vol, a.currentTime + t0 + .008)
  g.gain.exponentialRampToValueAtTime(.0001, a.currentTime + t0 + dur)
  o.connect(g).connect(a.destination)
  o.start(a.currentTime + t0)
  o.stop(a.currentTime + t0 + dur + .05)
}

function noise(t0, dur, vol = .15, freq = 2500, q = .8) {
  const a = ac(); if (!a || !enabled) return
  const len = Math.floor(a.sampleRate * dur), b = a.createBuffer(1, len, a.sampleRate), d = b.getChannelData(0)
  for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * (1 - i / len)
  const s = a.createBufferSource(); s.buffer = b
  const fl = a.createBiquadFilter(); fl.type = "bandpass"; fl.frequency.value = freq; fl.Q.value = q
  const g = a.createGain(); g.gain.value = vol
  s.connect(fl).connect(g).connect(a.destination)
  s.start(a.currentTime + t0)
}

export const SFX = {
  coin() { tone(1900, 0, .25, "sine", .14); tone(2600, .05, .35, "sine", .1) },
  coins() { for (let i = 0; i < 4; i++) tone(1700 + Math.random() * 900, i * .07, .22, "sine", .1) },
  paper() { noise(0, .18, .22, 3200, .6); noise(.08, .12, .15, 1800, .7) },
  flap() { noise(0, .28, .2, 1200, .5); tone(180, 0, .12, "triangle", .06) },
  chaching() { noise(0, .06, .25, 6000, 1); tone(1320, .05, .3, "square", .05); tone(1760, .12, .5, "sine", .15); tone(2200, .15, .5, "sine", .08) },
  oink() { [0, .22].forEach(t => tone(260, t, .16, "sawtooth", .09, 170)); noise(0, .12, .08, 700, 3) },
  thud() { tone(110, 0, .25, "sine", .25, 60) },
  fanfare() { [523, 659, 784, 1047].forEach((f, i) => tone(f, i * .11, .35, "triangle", .12)); tone(1047, .48, .6, "sine", .1) },
  tick() { tone(900, 0, .05, "square", .03) }
}

export function sfx(name) { SFX[name]?.() }
export function warmUp() { ac() }

export default class extends Controller {
  static targets = [ "toggle", "state" ]
  static values = { url: String }

  connect() {
    this.warm = () => ac()
    document.addEventListener("pointerdown", this.warm, { once: true })
    this.render()
  }

  disconnect() { document.removeEventListener("pointerdown", this.warm) }

  // data-action="sound#play" data-sound-name-param="tick"
  play({ params: { name } }) { sfx(name) }

  async toggle() {
    enabled = !enabled
    this.render()
    if (enabled) SFX.coin()
    const token = document.querySelector('meta[name="csrf-token"]')?.content
    const body = new FormData()
    body.append("user[sound_enabled]", enabled ? "1" : "0")
    await fetch(this.urlValue, { method: "PATCH", body, headers: { "X-CSRF-Token": token, Accept: "application/json" } })
  }

  // Settings > Appearance switch: the form saves it, this only applies it.
  set({ target }) {
    enabled = target.checked
    this.render()
    if (enabled) SFX.coin()
  }

  // A fixed label ("Sound") with aria-pressed carrying the state: no
  // "Sound off, pressed" double negative.
  render() {
    this.toggleTargets.forEach(t => t.setAttribute(t.getAttribute("role") === "menuitemcheckbox" ? "aria-checked" : "aria-pressed", enabled))
    this.stateTargets.forEach(t => { t.textContent = enabled ? "On" : "Off" })
  }
}
