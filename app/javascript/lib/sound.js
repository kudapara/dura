// Dura's sound engine. Synthesised with Web Audio, no files (BRAND.md, Sound).
//
//   voices ──► master gain (volume) ──► limiter (DynamicsCompressor) ──► speakers
//
// One AudioContext, made on the first user gesture and resumed on every
// gesture after that, because iOS Safari suspends it again after a call, a
// lock or a stream that arrives in the background. Every voice has its own
// attack and release ramp (no clicks), and a voice pool steals the oldest
// voice when cues overlap, so a goal on top of a spend never clips.
//
// The palette is one pentatonic set, C D E G A, so any two cues agree.
// The character is a quiet instrument: sine and triangle plucks with a fast
// attack and a short decay. Most cues are under 200 ms.
//
// The per-user preference is <meta name="sound-enabled">. It is read on every
// cue, so a Turbo morph or the Appearance switch that rewrites the meta takes
// effect at once. No meta (signed out, the landing page) means silence.

const NOTE = {
  C4: 261.63, E4: 329.63, G4: 392.0, A4: 440.0,
  C5: 523.25, D5: 587.33, E5: 659.25, G5: 783.99, A5: 880.0,
  C6: 1046.5, D6: 1174.66, E6: 1318.51, G6: 1567.98, A6: 1760.0
}

const VOLUME_KEY = "dura:volume"
const MAX_VOICES = 14
const PEAK = 0.6 // master ceiling before the limiter; the cues themselves are quiet

let ctx = null
let master = null
let limiter = null
let noiseBuffer = null
let unlocked = false
const voices = [] // { stop(at), end } oldest first
const lastPlayed = new Map()

// ---------- preference and volume ----------

export function soundEnabled() {
  const meta = document.querySelector('meta[name="sound-enabled"]')
  return meta ? meta.content === "true" : false
}

// The single place the preference changes on this page: the Appearance switch,
// the menu toggle and the styleguide all write the meta, and every cue reads it.
export function setSoundEnabled(on) {
  let meta = document.querySelector('meta[name="sound-enabled"]')
  if (!meta) {
    meta = document.createElement("meta")
    meta.name = "sound-enabled"
    document.head.appendChild(meta)
  }
  meta.content = on ? "true" : "false"
  document.dispatchEvent(new CustomEvent("sound:change", { detail: { enabled: !!on } }))
}

export function volume() {
  const v = parseFloat(localStorage.getItem(VOLUME_KEY))
  return Number.isFinite(v) ? Math.min(Math.max(v, 0), 1) : 0.7
}

export function setVolume(v) {
  const value = Math.min(Math.max(Number(v) || 0, 0), 1)
  try { localStorage.setItem(VOLUME_KEY, String(value)) } catch (e) {}
  if (master && ctx) master.gain.setTargetAtTime(gainFor(value), ctx.currentTime, 0.02)
}

// A perceptual curve: the slider's middle sounds like the middle.
const gainFor = (v) => PEAK * v * v

// ---------- context ----------

function context() {
  if (ctx) return ctx
  const AC = window.AudioContext || window.webkitAudioContext
  if (!AC) return null
  try {
    // Safari 17+: an "ambient" session mixes with other audio and obeys the
    // ring/silent switch, the polite behaviour for interface sounds.
    if (navigator.audioSession) navigator.audioSession.type = "ambient"
    ctx = new AC({ latencyHint: "interactive" })
  } catch (e) { return null }

  master = ctx.createGain()
  master.gain.value = gainFor(volume())
  limiter = ctx.createDynamicsCompressor()
  limiter.threshold.value = -12
  limiter.knee.value = 0
  limiter.ratio.value = 20
  limiter.attack.value = 0.002
  limiter.release.value = 0.12
  master.connect(limiter).connect(ctx.destination)

  // One second of white noise, made once and shared by every noise voice.
  noiseBuffer = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate)
  const data = noiseBuffer.getChannelData(0)
  for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1
  return ctx
}

// Called from inside a gesture handler. iOS needs resume() inside the gesture
// and, the first time, a sound actually started there: a one-sample silent buffer.
export function unlock() {
  const a = context()
  if (!a) return
  if (a.state !== "running") a.resume().catch(() => {})
  if (!unlocked) {
    const src = a.createBufferSource()
    src.buffer = a.createBuffer(1, 1, a.sampleRate)
    src.connect(a.destination)
    src.start(0)
    unlocked = true
  }
}

let listening = false
export function listenForGestures() {
  if (listening) return
  listening = true
  const opts = { capture: true, passive: true }
  for (const type of [ "pointerdown", "keydown", "touchend" ]) document.addEventListener(type, unlock, opts)
}

// ---------- voices ----------

function track(stop, end) {
  voices.push({ stop, end })
  const now = ctx.currentTime
  for (let i = voices.length - 1; i >= 0; i--) if (voices[i].end < now) voices.splice(i, 1)
  // Voice stealing: release the oldest quickly rather than let them pile up.
  while (voices.length > MAX_VOICES) voices.shift().stop(now)
}

// A soft plucked note: a sine fundamental with a quieter, faster-decaying
// triangle an octave up for the "pluck", through a gentle low-pass.
// t: seconds from now. dur: decay time to silence.
function pluck(freq, t = 0, { dur = 0.18, gain = 0.08, bright = 0.35, pan = 0, panTo = null, glide = 0, wave = "sine" } = {}) {
  const now = ctx.currentTime + t
  const out = ctx.createGain()
  out.gain.setValueAtTime(0, now)
  out.gain.linearRampToValueAtTime(gain, now + 0.004)
  out.gain.setTargetAtTime(0, now + 0.004, dur / 4.5)

  const lp = ctx.createBiquadFilter()
  lp.type = "lowpass"
  lp.frequency.setValueAtTime(Math.min(freq * 6, 12000), now)
  lp.frequency.setTargetAtTime(freq * 2, now, dur / 3)
  lp.Q.value = 0.4

  const body = ctx.createOscillator()
  body.type = wave
  body.frequency.setValueAtTime(freq * (1 + glide), now)
  if (glide) body.frequency.setTargetAtTime(freq, now, 0.03)

  const shine = ctx.createOscillator()
  shine.type = "triangle"
  shine.frequency.setValueAtTime(freq * 2 * (1 + glide), now)
  if (glide) shine.frequency.setTargetAtTime(freq * 2, now, 0.03)
  const shineGain = ctx.createGain()
  shineGain.gain.setValueAtTime(bright, now)
  shineGain.gain.setTargetAtTime(0, now, dur / 9)

  body.connect(lp)
  shine.connect(shineGain).connect(lp)
  lp.connect(out)
  const p = (pan || panTo !== null) && ctx.createStereoPanner ? ctx.createStereoPanner() : null
  if (p) {
    p.pan.setValueAtTime(pan, now)
    if (panTo !== null) p.pan.linearRampToValueAtTime(panTo, now + dur * 0.8)
    out.connect(p).connect(master)
  } else out.connect(master)

  const end = now + dur * 1.6 + 0.05
  body.start(now); shine.start(now)
  body.stop(end); shine.stop(end)
  track((at) => {
    out.gain.cancelScheduledValues(at)
    out.gain.setTargetAtTime(0, at, 0.006)
    try { body.stop(at + 0.05); shine.stop(at + 0.05) } catch (e) {}
  }, end)
}

// A tiny tick: a 4 ms band-passed noise click with a short sine body.
function tick(t = 0, { freq = NOTE.E6, gain = 0.035 } = {}) {
  const now = ctx.currentTime + t
  noise(t, { dur: 0.012, gain: gain * 0.9, freq: 4200, q: 1.6 })
  const o = ctx.createOscillator()
  o.type = "sine"
  o.frequency.value = freq
  const g = ctx.createGain()
  g.gain.setValueAtTime(0, now)
  g.gain.linearRampToValueAtTime(gain, now + 0.002)
  g.gain.setTargetAtTime(0, now + 0.002, 0.008)
  o.connect(g).connect(master)
  o.start(now); o.stop(now + 0.06)
  track((at) => { g.gain.cancelScheduledValues(at); g.gain.setTargetAtTime(0, at, 0.004) }, now + 0.06)
}

// Soft filtered noise, optionally sweeping its band (a breath, not a hiss).
function noise(t = 0, { dur = 0.08, gain = 0.02, freq = 2000, freqTo = null, q = 0.8 } = {}) {
  const now = ctx.currentTime + t
  const src = ctx.createBufferSource()
  src.buffer = noiseBuffer
  const bp = ctx.createBiquadFilter()
  bp.type = "bandpass"
  bp.Q.value = q
  bp.frequency.setValueAtTime(freq, now)
  if (freqTo) bp.frequency.exponentialRampToValueAtTime(freqTo, now + dur)
  const g = ctx.createGain()
  g.gain.setValueAtTime(0, now)
  g.gain.linearRampToValueAtTime(gain, now + Math.min(0.006, dur / 3))
  g.gain.setTargetAtTime(0, now + dur * 0.4, dur / 4)
  src.connect(bp).connect(g).connect(master)
  // Start somewhere random in the shared buffer so repeats differ slightly.
  src.start(now, Math.random() * 0.8, dur * 2)
  track((at) => { g.gain.cancelScheduledValues(at); g.gain.setTargetAtTime(0, at, 0.004) }, now + dur * 2)
}

// ---------- the nine cues ----------

export const CUES = {
  // a control changes: one soft tick, 30 ms
  tap() { tick(0) },

  // sheet or drawer: two notes rising, two falling, 90 ms
  open() {
    pluck(NOTE.E5, 0, { dur: 0.09, gain: 0.035, bright: 0.2 })
    pluck(NOTE.A5, 0.045, { dur: 0.11, gain: 0.035, bright: 0.2 })
    noise(0, { dur: 0.09, gain: 0.006, freq: 900, freqTo: 2200, q: 0.6 })
  },
  close() {
    pluck(NOTE.A5, 0, { dur: 0.09, gain: 0.03, bright: 0.2 })
    pluck(NOTE.E5, 0.045, { dur: 0.11, gain: 0.03, bright: 0.2 })
  },

  // cash lands in an envelope: one low, round pluck
  drop({ pan = 0 } = {}) {
    pluck(NOTE.G4, 0, { dur: 0.26, gain: 0.11, bright: 0.15, glide: 0.03, pan })
  },

  // a spend is recorded: two soft descending plucks
  spend() {
    pluck(NOTE.E6, 0, { dur: 0.12, gain: 0.05, bright: 0.3 })
    pluck(NOTE.C6, 0.07, { dur: 0.2, gain: 0.05, bright: 0.25 })
  },

  // cash moves between envelopes: one pluck panning from source to target
  move({ from = -0.6, to = 0.6 } = {}) {
    pluck(NOTE.D6, 0, { dur: 0.32, gain: 0.06, bright: 0.25, pan: from, panTo: to, glide: -0.02 })
  },

  // an IOU is squared: a resolved two-note chord (a fifth), after a lead-in
  settle() {
    pluck(NOTE.D6, 0, { dur: 0.08, gain: 0.03, bright: 0.2 })
    pluck(NOTE.C6, 0.06, { dur: 0.34, gain: 0.05, bright: 0.25 })
    pluck(NOTE.G5, 0.06, { dur: 0.34, gain: 0.045, bright: 0.2 })
  },

  // the savings pot is fed: three rising plucks
  save() {
    pluck(NOTE.C6, 0, { dur: 0.12, gain: 0.045 })
    pluck(NOTE.E6, 0.06, { dur: 0.12, gain: 0.045 })
    pluck(NOTE.G6, 0.12, { dur: 0.22, gain: 0.05 })
  },

  // a goal or milestone is reached: a five-note run and a held chord, under 1 s
  goal() {
    ;[ NOTE.C5, NOTE.D5, NOTE.E5, NOTE.G5, NOTE.A5 ].forEach((f, i) => pluck(f, i * 0.055, { dur: 0.14, gain: 0.04, bright: 0.25 }))
    ;[ NOTE.C6, NOTE.E6, NOTE.G6 ].forEach((f, i) => pluck(f, 0.3, { dur: 0.6, gain: 0.04 - i * 0.006, bright: 0.2, pan: (i - 1) * 0.3 }))
  },

  // an action is refused: one dull low note
  nope() {
    pluck(NOTE.C4, 0, { dur: 0.16, gain: 0.09, bright: 0.05, wave: "triangle", glide: 0.04 })
  }
}

// Names from before the rebrand, kept so old code and server effect scripts
// keep working. Each maps to the cue that carries the same meaning now.
export const ALIASES = {
  tick: "tap",
  coin: "settle",
  coins: "save",
  paper: "tap",
  flap: "open",
  chaching: "spend",
  oink: "save",
  thud: "close",
  fanfare: "goal"
}

export const resolve = (name) => (CUES[name] ? name : ALIASES[name])

// Play a cue. Silent when sound is off, the page is hidden, the browser has
// no Web Audio, or the same cue played in the last 40 ms (a double fire).
export function play(name, options = {}) {
  const cue = resolve(name)
  if (!cue || !soundEnabled() || document.visibilityState === "hidden") return false
  const a = context()
  if (!a) return false
  if (a.state !== "running") a.resume().catch(() => {})
  const now = performance.now()
  if (now - (lastPlayed.get(cue) || 0) < 40) return false
  lastPlayed.set(cue, now)
  try { CUES[cue](options) } catch (e) { return false }
  return true
}

export const NAMES = Object.keys(CUES)
