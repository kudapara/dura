// The public pages' only script: no framework, no imports, about 1.5 KB.
// - plays the hero's spend landing (the inline script in landing/_hero_ui rewinds it)
// - plays small interface moments ([data-play]) once they are in view
// - reveals sections on scroll where CSS scroll-driven animations are missing
// - registers the service worker, so the offline page is there for next time
const root = document.documentElement
const still = matchMedia("(prefers-reduced-motion: reduce)").matches || root.dataset.motion === "reduced"
const io = "IntersectionObserver" in window

function once(el, fn, threshold = 0.4) {
  if (!io) return fn()
  const o = new IntersectionObserver((es) => { if (es.some((e) => e.isIntersecting)) { o.disconnect(); fn() } }, { threshold })
  o.observe(el)
}

const money = (v, whole) => "$" + (whole ? Math.floor(v).toLocaleString("en-US") : v.toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 }))

function tick(el, from, to, ms = 600) {
  const cents = el.parentNode.querySelector("[data-cents]")
  const t0 = performance.now()
  const step = (now) => {
    const k = Math.min(1, (now - t0) / ms), e = 1 - Math.pow(1 - k, 4)
    const v = Math.round((from + (to - from) * e) * 100) / 100
    el.textContent = money(v, !!cents)
    if (cents) cents.textContent = "." + v.toFixed(2).split(".")[1]
    if (k < 1) requestAnimationFrame(step)
  }
  requestAnimationFrame(step)
}

const hero = document.getElementById("hero-ui")
if (hero && hero.dataset.state === "before") {
  once(hero, () => setTimeout(() => {
    hero.dataset.state = "note"
    setTimeout(() => {
      hero.dataset.state = "after"
      hero.querySelectorAll("[data-tick]").forEach((el) => tick(el, +el.dataset.before, +el.dataset.after))
      hero.querySelectorAll("[data-after-w]").forEach((el) => el.style.setProperty("--w", el.dataset.afterW))
    }, 420)
  }, 700), 0.3)
}

// [data-play] shows its final state until armed here, so no script and reduced motion see the result.
document.querySelectorAll("[data-play]").forEach((el) => {
  if (still) return
  el.dataset.armed = ""
  once(el, () => setTimeout(() => el.classList.add("played"), 500), 0.6)
})

if (!still && io && !CSS.supports("animation-timeline: view()")) {
  root.classList.add("rv-js")
  const o = new IntersectionObserver((es) => es.forEach((e) => {
    if (e.isIntersecting) { e.target.classList.add("in"); o.unobserve(e.target) }
  }), { rootMargin: "0px 0px -10% 0px" })
  document.querySelectorAll(".rv").forEach((el) => o.observe(el))
}

if ("serviceWorker" in navigator) {
  addEventListener("load", () => navigator.serviceWorker.register("/service-worker.js").catch(() => {}))
}
