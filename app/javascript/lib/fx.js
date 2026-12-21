import { play } from "lib/sound"
import { haptic } from "lib/haptics"
import { reduced, travel, pulse, celebrate, highlight, afterSheet } from "lib/motion"

// Feedback after something happens: toasts, the money-moved dot, the
// restrained celebration, and the server's effect scripts. Decorative motion
// only: every action also changes a number or shows a toast, and reduced
// motion keeps the state change while dropping the movement.
//
// Public API (kept from before the rebrand, other code imports these):
//   toast(message, { action, duration })   sfx is in controllers/sound_controller
//   flyBill(fromEnvelopeId, toEnvelopeId)  wobble(el)  dropCoins()
//   runEffects([[kind, delayMs, ...args]])

// ---------- toasts ----------

const MAX_TOASTS = 3
const EMOJI = /^(?:\p{Extended_Pictographic}|\p{Regional_Indicator})(?:️|‍(?:\p{Extended_Pictographic}))*\s*/u

function region() {
  let r = document.getElementById("toasts")
  if (!r) {
    r = document.createElement("div")
    r.id = "toasts"
    r.className = "toasts"
    r.setAttribute("role", "status")
    r.setAttribute("aria-live", "polite")
    document.body.appendChild(r)
  }
  raise(r)
  return r
}

// A sheet is a modal <dialog>: everything outside it is drawn under it and
// inert. While one is open the stack lives inside it, so "Recorded · Undo"
// stays visible and tappable; it goes back to <body> when the sheet closes.
function raise(r) {
  const modal = [ ...document.querySelectorAll("dialog[open]") ].reverse().find(d => d.matches(":modal"))
  const home = modal || document.body
  if (r.parentElement !== home) home.appendChild(r)
  if (modal && !modal._toastsHome) {
    modal._toastsHome = true
    modal.addEventListener("close", () => { modal._toastsHome = false; document.body.appendChild(r) }, { once: true })
  }
}

// toast("Spend recorded")
// toast("Spend recorded", { action: { label: "Undo", href: "/entries/4/undo", method: "post" } })
// toast("Copied", { action: { label: "Open", onClick: () => … } })
// The live region already exists (empty) in the layout; each toast is added to
// it empty and its words written a frame later, which screen readers announce
// reliably (an element inserted already filled is often missed).
export function toast(message, { action = null, duration = null, tone = null } = {}) {
  const text = String(message ?? "").replace(EMOJI, "").trim()
  if (!text) return null
  const host = region()
  const t = document.createElement("div")
  t.className = "toast"
  if (tone) t.dataset.tone = tone
  const msg = document.createElement("span")
  msg.className = "toast-msg"
  t.appendChild(msg)
  host.appendChild(t)

  requestAnimationFrame(() => {
    msg.textContent = text
    if (action?.label) t.appendChild(actionButton(action, () => dismiss(t)))
  })

  // Stack: newest at the bottom, at most three; the oldest leaves first.
  const live = [ ...host.querySelectorAll(".toast:not(.is-leaving)") ]
  live.slice(0, Math.max(0, live.length - MAX_TOASTS)).forEach(dismiss)

  // Auto-dismiss, paused while hovered or focused (WCAG 2.2.1).
  let remaining = duration ?? (action ? 6000 : 4000)
  let started = performance.now()
  let timer = setTimeout(() => dismiss(t), remaining)
  const pause = () => { clearTimeout(timer); remaining -= performance.now() - started }
  const resume = () => {
    if (t.matches(":hover, :focus-within")) return
    started = performance.now()
    clearTimeout(timer)
    timer = setTimeout(() => dismiss(t), Math.max(remaining, 1200))
  }
  t.addEventListener("pointerenter", pause)
  t.addEventListener("focusin", pause)
  t.addEventListener("pointerleave", resume)
  t.addEventListener("focusout", () => setTimeout(resume))
  t._dismissTimer = () => clearTimeout(timer)
  return t
}

function actionButton(action, done) {
  let el
  if (action.href) {
    el = document.createElement("a")
    el.href = action.href
    el.dataset.turboPrefetch = "false"
    if (action.method) el.dataset.turboMethod = action.method
  } else {
    el = document.createElement("button")
    el.type = "button"
  }
  el.className = "toast-act"
  el.textContent = action.label
  el.addEventListener("click", (event) => { action.onClick?.(event); done() })
  return el
}

export function dismiss(t) {
  if (!t || t.classList.contains("is-leaving")) return
  t._dismissTimer?.()
  t.classList.add("is-leaving")
  const anims = t.getAnimations?.() || []
  if (!anims.length) { t.remove(); return }
  Promise.all(anims.map(a => a.finished)).then(() => t.remove(), () => t.remove())
}

// ---------- money moving ----------

// The envelope on screen: a card on the table, its dot, or the piggy.
export function envelopeEl(id) {
  if (id === null || id === undefined || id === "") return null
  return document.querySelector(`.tbl [data-env="${id}"]`) ||
    document.querySelector(`.pigslot[data-env="${id}"]`) ||
    document.querySelector(`[data-env="${id}"]`)
}

function rectOf(id) {
  const el = envelopeEl(id)
  const target = el?.querySelector(".dot, .pig-ico") || el
  const r = target?.getBoundingClientRect()
  return r && r.width && r.bottom > 0 && r.top < innerHeight ? r : null
}

// Where a panned cue should sit: -1 left edge, 1 right edge.
const panOf = (rect) => rect ? Math.max(-0.8, Math.min(0.8, ((rect.left + rect.width / 2) / innerWidth) * 2 - 1)) : 0

// Cash moving: one accent dot travels from envelope to envelope on a soft arc,
// and the envelope that received it settles. With a cue, the sound plays as
// the dot leaves (pan follows it) and the haptic lands with it.
export function flyBill(from, to, cue = null) {
  const a = rectOf(from), b = rectOf(to)
  if (cue === "move") play("move", { from: panOf(a), to: panOf(b) })
  else if (cue === "drop") play("drop", { pan: panOf(b) })
  else if (cue) play(cue)
  const land = () => {
    if (cue) haptic(cue)
    const target = envelopeEl(to)
    if (target) { pulse(target, 1.02); highlight(target) }
  }
  // A spend leaves an envelope: nothing to travel to, the card answers.
  if (from && !to) {
    const source = envelopeEl(from)
    if (cue) haptic(cue)
    if (source) highlight(source)
    return
  }
  travel(a, b, { onLand: land })
}

// A short settle on the element that received money.
export function wobble(el) { pulse(el, 1.04) }

// Into the piggy: one dot drops into its icon, then it settles.
export function dropCoins() {
  const pig = document.querySelector(".pigslot")
  const icon = pig?.querySelector(".pig-ico")
  const r = icon?.getBoundingClientRect()
  play("save")
  const land = () => { haptic("save"); if (pig) { pulse(icon || pig, 1.08); highlight(pig) } }
  if (!r || !r.width) { land(); return }
  travel({ left: r.left, top: r.top - 64, width: r.width, height: r.height }, r, { onLand: land })
}

// ---------- celebration ----------

// ---------- server effect scripts ----------

// Steps: [[kind, delayMs, ...args], ...], from flash[:effects] or the
// "effects" stream action. Kinds: fly, sfx, toast, coins, and the
// newer pulse, haptic, celebrate. The scripts were written for the old sound
// set (paper, chaching, coins…); interpret() reads what kind of money moment
// the script describes and gives it the one cue BRAND.md names for it.
export function runEffects(steps) {
  if (!Array.isArray(steps) || !steps.length) return
  const plan = interpret(steps)
  // Wait for the streams that came with the effects to render, so the dot
  // measures the cards where they are now, not where they were.
  requestAnimationFrame(() => afterSheet(() => {
    for (const [ kind, delay, ...args ] of plan) {
      setTimeout(() => runStep(kind, args), delay || 0)
    }
  }))
}

// Old names and the new money cues: a fly or coins step already plays its
// cue, so a separate sfx step for the same moment would play it twice.
const MONEY_SOUNDS = new Set([ "paper", "coin", "coins", "chaching", "oink", "flap", "fanfare", "spend", "move", "save", "drop", "settle" ])

export function interpret(steps) {
  const flies = steps.filter(s => s[0] === "fly")
  const names = new Set(steps.filter(s => s[0] === "sfx").map(s => s[2]))
  const hasCoins = steps.some(s => s[0] === "coins")
  const money = flies.length > 0 || hasCoins
  return steps.flatMap(step => {
    const [ kind, delay, ...args ] = step
    if (kind === "fly") {
      const [ from, to, explicit ] = args
      let cue = "move"
      if (explicit) cue = explicit
      else if (from && to) cue = names.has("coin") ? "settle" : "move"
      else if (from && !to) cue = "spend"
      else if (!from && to) cue = "drop"
      return [ [ "fly", delay, from, to, cue ] ]
    }
    if (kind === "sfx" && money && MONEY_SOUNDS.has(args[0])) return []
    // There is no confetti any more: a routine moment says it with the cue.
    if (kind === "confetti") return []
    return [ step ]
  })
}

function runStep(kind, args) {
  switch (kind) {
    case "fly": flyBill(args[0], args[1], args[2] || null); break
    case "sfx": play(args[0]); haptic(args[0]); break
    case "haptic": haptic(args[0]); break
    case "toast": toast(args[0], args[1] || {}); break
    case "celebrate": celebrate({ near: envelopeEl(args[0]), burst: !!args[1] }); break
    case "coins": dropCoins(); break
    case "pulse": { const el = envelopeEl(args[0]); pulse(el); highlight(el); break }
  }
}

export { reduced }
