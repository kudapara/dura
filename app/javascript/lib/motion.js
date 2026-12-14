// The motion helpers CSS cannot do alone (BRAND.md, Motion). Durations and
// easings are read from tokens.css, so CSS stays the single source and the
// reduced-motion overrides there apply here too. Everything animates
// transform, opacity, clip-path, filter or colour only, cleans up after
// itself, and never blocks input (pointer-events stay as they were).
//
// Under reduced motion (the device setting or Settings > Appearance, which sets
// <html data-motion="reduced">) movement becomes a 100 ms fade or nothing, and
// the state change still shows.

const root = document.documentElement

export const reduced = () => root.dataset.motion === "reduced" ||
  matchMedia("(prefers-reduced-motion: reduce)").matches

const tokenCache = new Map()
export function token(name) {
  // Re-read when the motion setting changes; cheap otherwise.
  const key = `${name}|${reduced()}`
  if (!tokenCache.has(key)) tokenCache.set(key, getComputedStyle(root).getPropertyValue(name).trim())
  return tokenCache.get(key)
}

export const ms = (name) => {
  const v = token(name)
  return v.endsWith("ms") ? parseFloat(v) : parseFloat(v) * 1000 || 0
}

export const EASE = {
  out: () => token("--ease-out") || "cubic-bezier(.16,1,.3,1)",
  in: () => token("--ease-in") || "cubic-bezier(.7,0,.84,0)",
  inout: () => token("--ease-inout") || "cubic-bezier(.65,0,.35,1)",
  spring: () => token("--spring") || "cubic-bezier(.2,.9,.3,1.1)"
}

// el.animate with tokens: animate(el, frames, { d: "--d-2", ease: "out" }).
// Returns the Animation (or null), and drops will-change when it settles.
export function animate(el, frames, { d = "--d-2", ease = "out", delay = 0, fill = "none", composite } = {}) {
  if (!el?.animate) return null
  const duration = typeof d === "number" ? d : ms(d)
  el.style.willChange = "transform, opacity"
  const anim = el.animate(frames, { duration, delay, fill, easing: EASE[ease] ? EASE[ease]() : ease, composite })
  const done = () => { el.style.willChange = "" }
  anim.finished.then(done, done)
  return anim
}

// The reduced-motion stand-in for any entrance: a 100 ms fade.
export const fadeIn = (el) => animate(el, [ { opacity: 0 }, { opacity: 1 } ], { d: 100, ease: "linear" })

// ---------- after the sheet ----------

// Changes behind a sheet that is closing wait for it to leave (--d-2 plus a
// beat), so the roll, the fill and the dot are seen rather than hidden.
let lastSheetClose = -Infinity
export const markSheetClosed = () => { lastSheetClose = performance.now() }
export function sheetWait() {
  if (document.querySelector("dialog[open]")) return 240
  return Math.max(0, 240 - (performance.now() - lastSheetClose))
}
export function afterSheet(fn) {
  const wait = sheetWait()
  if (wait) setTimeout(fn, wait)
  else requestAnimationFrame(fn)
}

// ---------- press, pulse, shake, highlight ----------

// A short settle on something that just received money or changed.
export function pulse(el, scale = 1.03) {
  if (!el) return null
  if (reduced()) return null
  return animate(el, [ { transform: "scale(1)" }, { transform: `scale(${scale})` }, { transform: "scale(1)" } ], { d: "--d-3", ease: "out" })
}

// A refused action: 0, -6, 5, -3, 0 px on X. Reduced motion: no shake (the
// error text, border and focus carry it).
export function shake(el) {
  if (!el || reduced()) return null
  return animate(el, [
    { transform: "translateX(0)" }, { transform: "translateX(-6px)" }, { transform: "translateX(5px)" },
    { transform: "translateX(-3px)" }, { transform: "translateX(0)" }
  ], { d: 260, ease: "linear" })
}

// Highlight-then-settle for a row or card that was just added or changed:
// an accent wash that fades out (motion.css .m-hl). Colour only, so it shows
// under reduced motion too.
export function highlight(el) {
  if (!el) return
  el.classList.remove("m-hl")
  // Restart without a forced reflow: drop any running highlight animation first.
  el.getAnimations?.().forEach(a => { if (a.animationName === "m-hl") a.cancel() })
  requestAnimationFrame(() => {
    el.classList.add("m-hl")
    el.addEventListener("animationend", () => el.classList.remove("m-hl"), { once: true })
  })
}

// A row that just arrived: rises 6 px and fades in, then highlights.
export function enter(el, delay = 0) {
  if (!el) return null
  if (reduced()) return fadeIn(el)
  return animate(el, [
    { opacity: 0.01, translate: "0 6px" }, { opacity: 1, translate: "0 0" }
  ], { d: "--d-2", ease: "out", delay, fill: "backwards" })
}

// ---------- stagger ----------

// Lists stagger in at 20 ms per row, eight rows at most; the rest arrive with
// the eighth. Called on a first visit only (lib/interactions.js decides).
// Entrances move with the individual `translate` property, so they compose
// with an element's own transform (a press, a hover lift) instead of
// replacing it, and start at 1% opacity rather than 0 so the row is still
// "there" for anything that asks while it arrives.
export function stagger(items, { step = 20, max = 8 } = {}) {
  if (reduced()) return
  ;[ ...items ].slice(0, 24).forEach((el, i) => {
    if (el.offsetParent === null) return
    animate(el, [ { opacity: 0.01, translate: "0 4px" }, { opacity: 1, translate: "0 0" } ],
      { d: "--d-2", ease: "out", delay: Math.min(i, max) * step, fill: "backwards" })
  })
}

// ---------- FLIP ----------

// measure(elements) → Map(el → rect); then, after the DOM changes, flip(map)
// slides each element from where it was to where it is now.
export function measure(elements) {
  const map = new Map()
  for (const el of elements) map.set(el, el.getBoundingClientRect())
  return map
}

export function flip(before, { d = "--d-3", ease = "out", keyOf = null } = {}) {
  if (reduced()) return
  const anims = []
  for (const [ key, first ] of before) {
    const el = keyOf ? keyOf(key) : key
    if (!el?.isConnected) continue
    const last = el.getBoundingClientRect()
    const dx = first.left - last.left, dy = first.top - last.top
    if (Math.abs(dx) < 1 && Math.abs(dy) < 1) continue
    // Ignore elements that scrolled out of view or jumped across the page.
    if (Math.abs(dy) > innerHeight * 1.5) continue
    anims.push(animate(el, [ { transform: `translate(${dx}px, ${dy}px)` }, { transform: "none" } ], { d, ease }))
  }
  return anims
}

// ---------- amounts ----------

// Parse "$1,284.50", "-$18", "R 1 284,50" or "1,284.50 ZWG" into cents and a
// template that can print any other value the same way.
export function parseMoney(text) {
  const m = String(text).trim().match(/^(.*?)(\d[\d,.   ]*\d|\d)(.*)$/s)
  if (!m) return null
  let [ , prefix, digits, suffix ] = m
  const neg = /[-−]/.test(prefix)
  prefix = prefix.replace(/[-−]/, "")
  // Decimal separator: the last . or , followed by exactly two digits.
  const dec = digits.match(/([.,])(\d{2})$/)
  const decimalSep = dec ? dec[1] : null
  const intPart = dec ? digits.slice(0, -3) : digits
  const groupSep = (intPart.match(/[^\d]/) || [ null ])[0]
  const whole = parseInt(intPart.replace(/\D/g, ""), 10) || 0
  const cents = whole * 100 + (dec ? parseInt(dec[2], 10) : 0)
  return { cents: neg ? -cents : cents, prefix, suffix, decimalSep, groupSep, negSign: (m[1].match(/[-−]/) || [ "-" ])[0] }
}

export function printMoney(cents, t, decimals = !!t.decimalSep) {
  const neg = cents < 0, abs = Math.abs(Math.round(cents))
  let whole = String(Math.floor(abs / 100))
  if (t.groupSep) whole = whole.replace(/\B(?=(\d{3})+(?!\d))/g, t.groupSep)
  const body = decimals ? `${whole}${t.decimalSep || "."}${String(abs % 100).padStart(2, "0")}` : whole
  return `${neg ? t.negSign : ""}${t.prefix}${body}${t.suffix}`
}

// Roll an amount from its old text to the one it shows now. The real element
// keeps the real value (screen readers read it, layout uses it); a visual copy
// laid over it counts. Hero amounts split into .whole and .cents keep that
// split while rolling.
const rolling = new WeakMap()
export function roll(el, fromText, { d = "--d-4", delay = 0, startAt = null } = {}) {
  if (!el || reduced()) return
  const toText = visibleText(el)
  const from = parseMoney(fromText), to = parseMoney(toText)
  if (!from || !to || from.cents === to.cents) return
  rolling.get(el)?.stop()

  const duration = ms(d)
  const decimals = !!(from.decimalSep || to.decimalSep)
  const split = el.querySelector(":scope > .whole")
  const overlay = document.createElement("span")
  overlay.className = "m-roll"
  overlay.setAttribute("aria-hidden", "true")
  const align = getComputedStyle(el).textAlign
  if (align === "right" || align === "end") overlay.style.justifyContent = "flex-end"
  else if (align === "center") overlay.style.justifyContent = "center"
  el.classList.add("m-rolling")
  el.appendChild(overlay)

  const paint = (cents) => {
    const text = printMoney(cents, { ...to, decimalSep: to.decimalSep || from.decimalSep }, decimals)
    if (split) {
      const m = text.match(/^(.*\d)([.,]\d{2})(\D*)$/)
      overlay.innerHTML = ""
      const w = document.createElement("span"); w.className = "whole"; w.textContent = m ? m[1] : text
      overlay.appendChild(w)
      if (m) { const c = document.createElement("span"); c.className = "cents"; c.textContent = m[2] + m[3]; overlay.appendChild(c) }
    } else overlay.textContent = text
  }

  const start = startAt ?? performance.now() + delay
  const ease = (x) => 1 - Math.pow(1 - x, 4) // ease-out quart, close to --ease-out
  let raf
  const stop = () => {
    cancelAnimationFrame(raf)
    overlay.remove()
    el.classList.remove("m-rolling")
    rolling.delete(el)
  }
  const frame = (now) => {
    const x = Math.min(Math.max(now - start, 0) / duration, 1)
    paint(from.cents + (to.cents - from.cents) * ease(x))
    if (x < 1 && el.isConnected) raf = requestAnimationFrame(frame)
    else stop()
  }
  paint(from.cents)
  raf = requestAnimationFrame(frame)
  rolling.set(el, { stop, fromText, start })
}

// An amount mid-roll: where it started and when, so a replacement can carry on.
export const rollState = (el) => {
  const r = rolling.get(el)
  return r ? { fromText: r.fromText, start: r.start } : null
}

// The text a sighted person sees: skips .sr-only and any roll overlay.
export function visibleText(el) {
  let out = ""
  for (const node of el.childNodes) {
    if (node.nodeType === Node.TEXT_NODE) out += node.textContent
    else if (node.nodeType === Node.ELEMENT_NODE && !node.matches(".sr-only, .m-roll, [aria-hidden=true]")) out += visibleText(node)
  }
  return out.trim()
}

// ---------- progress ----------

// Draw a bar from its old fill to its new one. The bar's own width is already
// the new value; scaleX from old/new to 1 draws it there without layout.
export function fill(el, fromRatio, { delay = 0 } = {}) {
  if (!el || reduced()) return
  const to = el.getBoundingClientRect().width
  const track = el.parentElement?.getBoundingClientRect().width || 0
  if (!to || !track) return
  const from = fromRatio * track
  if (Math.abs(from - to) < 1) return
  el.style.transformOrigin = "left center"
  animate(el, [ { transform: `scaleX(${Math.max(from / to, 0)})` }, { transform: "scaleX(1)" } ], { d: "--d-4", ease: "out", delay, fill: "backwards" })
}

// ---------- money moved ----------

// One accent dot travels from a source rect to a target rect on a soft arc,
// then the target settles. Rects may be null (off-screen, or the sheet): the
// dot then starts or ends at the bottom centre, where the sheet was.
export function travel(fromRect, toRect, { onLand } = {}) {
  if (reduced()) { onLand?.(); return null }
  const a = fromRect || { left: innerWidth / 2 - 6, top: innerHeight - 96, width: 12, height: 12 }
  const b = toRect || { left: innerWidth / 2 - 6, top: innerHeight - 96, width: 12, height: 12 }
  const dot = document.createElement("span")
  dot.className = "m-dot"
  dot.setAttribute("aria-hidden", "true")
  const x0 = a.left + a.width / 2 - 6, y0 = a.top + a.height / 2 - 6
  dot.style.left = x0 + "px"
  dot.style.top = y0 + "px"
  document.body.appendChild(dot)
  const dx = b.left + b.width / 2 - 6 - x0, dy = b.top + b.height / 2 - 6 - y0
  const lift = Math.min(48, 16 + Math.hypot(dx, dy) * 0.12)
  const anim = animate(dot, [
    { transform: "translate(0,0) scale(.4)", opacity: 0 },
    { transform: `translate(${dx * 0.08}px, ${dy * 0.08 - lift * 0.3}px) scale(1)`, opacity: 1, offset: 0.12 },
    { transform: `translate(${dx * 0.5}px, ${dy * 0.5 - lift}px) scale(1)`, opacity: 1, offset: 0.5 },
    { transform: `translate(${dx}px, ${dy}px) scale(.7)`, opacity: 1, offset: 0.92 },
    { transform: `translate(${dx}px, ${dy}px) scale(.2)`, opacity: 0 }
  ], { d: 460, ease: "inout" })
  const land = () => { dot.remove(); onLand?.() }
  anim ? anim.finished.then(land, land) : land()
  return anim
}

// ---------- celebration ----------

// Restrained (BRAND.md): a checkmark that draws itself and a brief accent
// glow. A reached goal adds one short burst of a dozen accent geometric
// particles from the thing that was celebrated. Reduced motion: the check
// fades in and out, no particles.
const CHECK = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5.5 12.5l4.2 4.2 8.8-9.4"/></svg>'

export function celebrate({ near = null, burst = false } = {}) {
  const r = near?.getBoundingClientRect?.()
  const visible = r && r.bottom > 0 && r.top < innerHeight && r.width > 0
  // Sit just above what is being celebrated (below it if there is no room),
  // never on top of its words.
  const cx = visible ? Math.min(Math.max(r.left + r.width / 2, 40), innerWidth - 40) : innerWidth / 2
  const cy = !visible ? innerHeight * 0.4 : (r.top > 72 ? r.top - 36 : r.bottom + 36)

  const badge = document.createElement("div")
  badge.className = "m-celebrate"
  badge.setAttribute("aria-hidden", "true")
  badge.innerHTML = CHECK
  badge.style.left = cx + "px"
  badge.style.top = cy + "px"
  document.body.appendChild(badge)

  const remove = () => badge.remove()
  if (reduced()) {
    animate(badge, [ { opacity: 0 }, { opacity: 1, offset: 0.15 }, { opacity: 1, offset: 0.8 }, { opacity: 0 } ], { d: 900, ease: "linear" })
      ?.finished.then(remove, remove)
    return
  }
  badge.classList.add("is-drawing")
  // Easing per segment: arrive with --ease-out, hold, leave with --ease-in.
  animate(badge, [
    { opacity: 0, transform: "translate(-50%,-50%) scale(.8)", easing: EASE.out() },
    { opacity: 1, transform: "translate(-50%,-50%) scale(1)", offset: 0.25 },
    { opacity: 1, transform: "translate(-50%,-50%) scale(1)", offset: 0.8, easing: EASE.in() },
    { opacity: 0, transform: "translate(-50%,-50%) scale(.96)" }
  ], { d: 1100, ease: "linear" })?.finished.then(remove, remove)

  if (near && visible) {
    near.classList.add("m-glow")
    setTimeout(() => near.classList.remove("m-glow"), 900)
  }
  if (burst) particles(cx, cy)
}

function particles(cx, cy, n = 12) {
  const shapes = [ "sq", "ci", "tr" ]
  for (let i = 0; i < n; i++) {
    const p = document.createElement("span")
    p.className = `m-part ${shapes[i % 3]}`
    p.setAttribute("aria-hidden", "true")
    p.style.left = cx + "px"
    p.style.top = cy + "px"
    document.body.appendChild(p)
    const angle = (Math.PI * 2 * i) / n + (Math.random() - 0.5) * 0.5
    const dist = 56 + Math.random() * 40
    const x = Math.cos(angle) * dist, y = Math.sin(angle) * dist
    const spin = (Math.random() - 0.5) * 240
    animate(p, [
      { transform: "translate(-50%,-50%) scale(.4) rotate(0deg)", opacity: 0 },
      { opacity: 1, offset: 0.15 },
      { transform: `translate(calc(-50% + ${x}px), calc(-50% + ${y + 18}px)) scale(1) rotate(${spin}deg)`, opacity: 0 }
    ], { d: 720 + Math.random() * 180, ease: "out", delay: 120 })?.finished.then(() => p.remove(), () => p.remove())
  }
}
