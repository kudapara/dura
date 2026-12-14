import { sfx } from "controllers/sound_controller"

// Small, quiet motion. Decorative only: every action also has a toast or a
// visible state change, and reduced motion skips all of it. Reduced motion is
// the device setting or the user's own (Settings > Appearance, data-motion).
const reduced = () => document.documentElement.dataset.motion === "reduced" ||
  matchMedia("(prefers-reduced-motion: reduce)").matches
const token = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim()
const SPRING = "cubic-bezier(.2,.9,.3,1.1)"

function rectOf(id) {
  if (!id) return null
  const el = document.querySelector(`.tbl [data-env="${id}"] .dot`) ||
    document.querySelector(`.tbl [data-env="${id}"]`) ||
    document.querySelector(`.pigslot[data-env="${id}"] .pig-ico`)
  return el ? el.getBoundingClientRect() : null
}

// Toasts stack in the page's live region (#toasts), so screen readers hear them.
export function toast(message) {
  const region = document.getElementById("toasts")
  const t = document.createElement("div")
  t.className = "toast"
  t.textContent = message
  if (region) region.appendChild(t)
  else { t.setAttribute("role", "status"); document.body.appendChild(t) }
  setTimeout(() => t.remove(), 3200)
}

// Cash moving: one accent dot travels from envelope to envelope on a soft arc.
export function flyBill(from, to) {
  if (reduced()) return
  const a = rectOf(from) || { left: innerWidth / 2 - 6, top: innerHeight - 80, width: 12, height: 12 }
  const b = rectOf(to) || { left: innerWidth / 2 - 6, top: -40, width: 12, height: 12 }
  const el = document.createElement("div")
  el.className = "fly"
  el.style.left = (a.left + a.width / 2 - 6) + "px"
  el.style.top = (a.top + a.height / 2 - 6) + "px"
  document.body.appendChild(el)
  const dx = (b.left + b.width / 2) - (a.left + a.width / 2), dy = (b.top + b.height / 2) - (a.top + a.height / 2)
  el.animate([
    { transform: "translate(0,0) scale(.6)", opacity: 0 },
    { transform: `translate(${dx * .1}px,${dy * .1 - 8}px) scale(1)`, opacity: 1, offset: .15 },
    { transform: `translate(${dx * .5}px,${dy * .5 - 36}px) scale(1)`, opacity: 1 },
    { transform: `translate(${dx}px,${dy}px) scale(.5)`, opacity: 0 }
  ], { duration: 620, easing: "cubic-bezier(.3,.7,.4,1)" }).onfinish = () => el.remove()
}

// A short settle on the element that received money.
export function wobble(el) {
  if (!el || reduced()) return
  el.animate([ { transform: "scale(1)" }, { transform: "scale(1.06)" }, { transform: "scale(1)" } ], { duration: 360, easing: SPRING })
}

// Into the piggy: three dots drop into its icon, then it settles.
export function dropCoins() {
  if (reduced()) return
  const target = document.querySelector(".pigslot .pig-ico")
  const r = target?.getBoundingClientRect(); if (!r) return
  for (let i = 0; i < 3; i++) {
    const c = document.createElement("div")
    c.className = "coin"
    c.style.left = (r.left + r.width / 2 - 5 + (i - 1) * 6) + "px"
    c.style.top = (r.top - 48) + "px"
    document.body.appendChild(c)
    c.animate([
      { transform: "translateY(0)", opacity: 0 }, { opacity: 1, offset: .2 },
      { transform: "translateY(52px) scale(.6)", opacity: 0 }
    ], { duration: 480, delay: i * 90, easing: "cubic-bezier(.5,0,.8,.6)", fill: "backwards" }).onfinish = () => c.remove()
  }
  setTimeout(() => wobble(target), 520)
}

// Celebration: small rounded rectangles in the accent and status colours.
let parts = [], raf = null, palette = []
export function confetti(n) {
  if (reduced()) return
  const cv = document.getElementById("confetti"); if (!cv) return
  cv.width = innerWidth * devicePixelRatio; cv.height = innerHeight * devicePixelRatio
  palette = [ "--accent", "--pos", "--env-amber", "--env-teal", "--env-rose" ].map(token).filter(Boolean)
  for (let i = 0; i < n; i++) parts.push({ x: innerWidth * (.2 + Math.random() * .6), y: innerHeight * .35, vx: (Math.random() - .5) * 8, vy: -Math.random() * 10 - 4, r: Math.random() * 6.28, vr: (Math.random() - .5) * .25, c: palette[i % palette.length], w: 5 + Math.random() * 4, life: 0 })
  if (!raf) loop()
}

function loop() {
  const cv = document.getElementById("confetti"); if (!cv) { parts = []; raf = null; return }
  const cx = cv.getContext("2d"), d = devicePixelRatio
  cx.clearRect(0, 0, cv.width, cv.height)
  parts.forEach(p => {
    p.vy += .3; p.vx *= .99; p.x += p.vx; p.y += p.vy; p.r += p.vr; p.life++
    cx.save(); cx.translate(p.x * d, p.y * d); cx.rotate(p.r)
    cx.scale(Math.abs(Math.cos(p.r * 2)) + .2, 1)
    cx.fillStyle = p.c
    cx.beginPath(); cx.roundRect(-p.w * d / 2, -p.w * d * .3, p.w * d, p.w * d * .6, 1.5 * d); cx.fill()
    cx.restore()
  })
  parts = parts.filter(p => p.y < innerHeight + 40 && p.life < 240)
  raf = parts.length ? requestAnimationFrame(loop) : (cx.clearRect(0, 0, cv.width, cv.height), null)
}

// Server-chosen effect scripts: [[kind, delayMs, ...args], ...]
export function runEffects(steps) {
  for (const [kind, delay, ...args] of steps) {
    setTimeout(() => {
      switch (kind) {
        case "fly": flyBill(args[0], args[1]); break
        case "sfx": sfx(args[0]); break
        case "toast": toast(args[0]); break
        case "confetti": confetti(args[0]); break
        case "coins": dropCoins(); break
      }
    }, delay || 0)
  }
}
