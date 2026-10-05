import { sfx } from "controllers/sound_controller"

// Motion ported from the prototype. Decorative only: every action also has a
// toast or a visible state change, and reduced motion skips all of it.
const reduced = () => matchMedia("(prefers-reduced-motion:reduce)").matches
const symbol = () => document.querySelector('meta[name="currency-symbol"]')?.content || "$"

function rectOf(id) {
  if (!id) return null
  const el = document.querySelector(`.tbl [data-env="${id}"]`) ||
    (document.querySelector(`.pigslot[data-env="${id}"] svg`))
  return el ? el.getBoundingClientRect() : null
}

export function toast(message) {
  const t = document.createElement("div")
  t.className = "toast"
  t.setAttribute("role", "status")
  t.textContent = message
  document.body.appendChild(t)
  setTimeout(() => t.remove(), 3200)
}

export function flyBill(from, to) {
  if (reduced()) return
  const a = rectOf(from) || { left: innerWidth / 2 - 32, top: innerHeight - 80, width: 64, height: 30 }
  const b = rectOf(to) || { left: innerWidth / 2 - 32, top: -60, width: 64, height: 30 }
  const el = document.createElement("div")
  el.className = "fly bill"
  el.style.height = "30px"
  el.innerHTML = `<span>${symbol()}</span>`
  el.style.left = (a.left + a.width / 2 - 32) + "px"
  el.style.top = (a.top + a.height / 2 - 15) + "px"
  document.body.appendChild(el)
  const dx = (b.left + b.width / 2) - (a.left + a.width / 2), dy = (b.top + b.height / 2) - (a.top + a.height / 2)
  el.animate([
    { transform: "translate(0,0) rotate(0) scale(1)", opacity: 1 },
    { transform: `translate(${dx * .5}px,${dy * .5 - 80}px) rotate(160deg) scale(1.15)`, opacity: 1 },
    { transform: `translate(${dx}px,${dy}px) rotate(340deg) scale(.6)`, opacity: to ? 0.2 : 0 }
  ], { duration: 800, easing: "cubic-bezier(.3,.7,.4,1)" }).onfinish = () => el.remove()
}

export function wobble(el) {
  if (!el) return
  el.classList.remove("pig-wobble"); void el.offsetWidth; el.classList.add("pig-wobble")
}

export function dropCoins() {
  if (reduced()) return
  const svg = document.querySelector(".pigslot svg")
  const r = svg?.getBoundingClientRect(); if (!r) return
  for (let i = 0; i < 5; i++) {
    const c = document.createElement("div")
    c.className = "coin"
    c.style.left = (r.left + r.width * .47 + (Math.random() * 16 - 8)) + "px"
    c.style.top = (r.top - 90) + "px"
    document.body.appendChild(c)
    c.animate([
      { transform: "translateY(0) rotateY(0)", opacity: 0 }, { opacity: 1, offset: .15 },
      { transform: "translateY(100px) rotateY(720deg)", opacity: 1, offset: .85 },
      { transform: "translateY(112px) scale(.4)", opacity: 0 }
    ], { duration: 700, delay: i * 110, easing: "cubic-bezier(.5,0,.8,.6)", fill: "backwards" }).onfinish = () => c.remove()
  }
  setTimeout(() => wobble(document.querySelector(".pigslot svg")), 650)
}

let parts = [], raf = null
export function confetti(n) {
  if (reduced()) return
  const cv = document.getElementById("confetti"); if (!cv) return
  cv.width = innerWidth * devicePixelRatio; cv.height = innerHeight * devicePixelRatio
  for (let i = 0; i < n; i++) parts.push({ x: innerWidth * (.2 + Math.random() * .6), y: innerHeight * .35, vx: (Math.random() - .5) * 9, vy: -Math.random() * 11 - 4, r: Math.random() * 6.28, vr: (Math.random() - .5) * .3, k: Math.random() < .45 ? "bill" : "coin", life: 0 })
  if (!raf) loop()
}

function loop() {
  const cv = document.getElementById("confetti"); if (!cv) { parts = []; raf = null; return }
  const cx = cv.getContext("2d"), d = devicePixelRatio
  cx.clearRect(0, 0, cv.width, cv.height)
  parts.forEach(p => {
    p.vy += .32; p.vx *= .99; p.x += p.vx; p.y += p.vy; p.r += p.vr; p.life++
    cx.save(); cx.translate(p.x * d, p.y * d); cx.rotate(p.r)
    if (p.k === "bill") { cx.fillStyle = "#7FA67A"; cx.fillRect(-12 * d, -6 * d, 24 * d, 12 * d); cx.strokeStyle = "#4E7A55"; cx.lineWidth = 1.5 * d; cx.strokeRect(-12 * d, -6 * d, 24 * d, 12 * d) }
    else { cx.scale(Math.abs(Math.cos(p.r * 2)) + .15, 1); cx.fillStyle = "#E8B93A"; cx.beginPath(); cx.arc(0, 0, 6 * d, 0, 7); cx.fill() }
    cx.restore()
  })
  parts = parts.filter(p => p.y < innerHeight + 40 && p.life < 260)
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
