// App-wide micro-interactions, attached by events and selectors that already
// exist, so they keep working while the views around them change:
//
//   change on a checkbox, radio, switch or select   tap cue and haptic
//   a segmented control                             its thumb slides (spring)
//   a <dialog> opening or closing                   open / close cues
//   turbo:submit-start / -end                       the submitter spins, then ticks
//   invalid (native) or a 422 re-render             the field shakes, nope
//   turbo:before-stream-render                      amounts roll, bars fill, new rows
//                                                   rise and highlight, removed rows leave
//   turbo:before-render (morph) / turbo:morph       the same for a refresh, plus FLIP
//                                                   for cards that moved
//   turbo:load (first visit to a page)              rows stagger in
//   the Appearance theme and accent                 cross-fade in a view transition
//   Arrange's up and down buttons                   rows slide to their new place (FLIP)
//   a sheet link waiting on the server              the link dims softly
//   pull down on the table (installed app)          refresh
//
// Nothing here changes what a control does. Reduced motion is handled in the
// helpers (lib/motion.js) and in motion.css.
import { play, listenForGestures } from "lib/sound"
import { haptic } from "lib/haptics"
import { sheetWait, markSheetClosed, reduced, roll, rollState, fill, visibleText, highlight, enter, shake, stagger, measure, flip, animate } from "lib/motion"

listenForGestures()

// ---------------------------------------------------------------------------
// Controls: one soft tick when a control changes
// ---------------------------------------------------------------------------
document.addEventListener("change", (event) => {
  const el = event.target
  if (!(el instanceof HTMLInputElement || el instanceof HTMLSelectElement)) return
  if (el instanceof HTMLInputElement && ![ "checkbox", "radio" ].includes(el.type)) return
  // The sound switch speaks for itself (sound_controller previews the new state).
  if (el.dataset.action?.includes("sound#")) return
  play("tap")
  haptic("tap")
  if (el.type === "radio" && el.closest(".seg")) slideThumb(el)
}, true)

// The segmented control's thumb slides from the old choice to the new one.
const lastChoice = new WeakMap()
document.addEventListener("pointerdown", rememberSeg, true)
document.addEventListener("keydown", rememberSeg, true)
function rememberSeg(event) {
  const seg = event.target.closest?.(".seg")
  if (!seg) return
  const current = seg.querySelector("label:has(input:checked)")
  if (current) lastChoice.set(seg, current.getBoundingClientRect())
}

function slideThumb(input) {
  const seg = input.closest(".seg")
  const label = input.closest("label")
  const from = lastChoice.get(seg)
  lastChoice.delete(seg)
  if (!seg || !label || !from || reduced()) return
  const to = label.getBoundingClientRect()
  const box = seg.getBoundingClientRect()
  if (Math.abs(from.left - to.left) < 1) return
  seg.querySelector(":scope > .m-thumb")?.remove()
  const thumb = document.createElement("span")
  thumb.className = "m-thumb"
  thumb.setAttribute("aria-hidden", "true")
  Object.assign(thumb.style, {
    left: `${to.left - box.left - seg.clientLeft}px`, top: `${to.top - box.top - seg.clientTop}px`,
    width: `${to.width}px`, height: `${to.height}px`
  })
  seg.classList.add("m-sliding")
  seg.prepend(thumb)
  const anim = animate(thumb, [
    { transform: `translateX(${from.left - to.left}px) scaleX(${from.width / to.width})`, transformOrigin: "left" },
    { transform: "none", transformOrigin: "left" }
  ], { d: "--d-3", ease: "spring" })
  const done = () => { thumb.remove(); seg.classList.remove("m-sliding") }
  anim ? anim.finished.then(done, done) : done()
}

// ---------------------------------------------------------------------------
// Sheets and drawers: open and close cues, whoever opens them
// ---------------------------------------------------------------------------
let opening = null
const doneOpening = () => { opening?.classList.remove("m-opening"); opening = null }
new MutationObserver((records) => {
  for (const r of records) {
    const el = r.target
    if (!(el instanceof HTMLDialogElement)) continue
    const open = el.hasAttribute("open")
    if (open === (r.oldValue !== null)) continue
    play(open ? "open" : "close")
    if (open) doneOpening()
    else markSheetClosed()
  }
}).observe(document.documentElement, { attributes: true, attributeFilter: [ "open" ], attributeOldValue: true, subtree: true })

// ---------------------------------------------------------------------------
// Forms: busy submitter, a brief tick on success, a shake on refusal
// ---------------------------------------------------------------------------
document.addEventListener("turbo:submit-start", (event) => {
  const submitter = event.detail.formSubmission?.submitter || event.target.querySelector("button[type=submit], button:not([type])")
  if (!submitter?.classList.contains("btn")) return
  submitter.dataset.busy = ""
  submitter.setAttribute("aria-busy", "true")
  submitter._busySince = performance.now()
})

document.addEventListener("turbo:submit-end", (event) => {
  const form = event.target
  const submitter = event.detail.formSubmission?.submitter || form.querySelector("[data-busy]")
  if (submitter) {
    delete submitter.dataset.busy
    submitter.removeAttribute("aria-busy")
    if (event.detail.success && submitter.isConnected && submitter.classList.contains("btn") && !form.closest("dialog[open]")) {
      submitter.dataset.done = ""
      setTimeout(() => delete submitter.dataset.done, 900)
    }
  }
  const status = event.detail.fetchResponse?.statusCode
  if (status === 422) refusedAfterRender(form.closest("turbo-frame") || document)
})

// A 422 re-renders the form: find the invalid field once it is on screen.
function refusedAfterRender(scope) {
  let tries = 0
  const look = () => {
    const root = scope.isConnected === false ? document : scope
    const field = root.querySelector?.("[aria-invalid=true], .field_with_errors .inp, .inp.is-invalid")
    const message = root.querySelector?.(".err, .flash.alert, [role=alert]")
    const target = field?.closest(".money-field, .affix") || field || message
    if (target) { refuse(target); return }
    if (++tries < 12) requestAnimationFrame(look)
  }
  requestAnimationFrame(look)
}

// A refused action: the nope cue, its haptic and one shake. Exported for the
// money sheets' own checks (spend, move, cash in), which refuse before the
// form is sent.
export function refuse(target) {
  play("nope")
  haptic("nope")
  shake(target)
}

// Native validation (required, min, pattern): one shake and one nope per submit.
let lastInvalid = 0
document.addEventListener("invalid", (event) => {
  const now = performance.now()
  if (now - lastInvalid < 400) return
  lastInvalid = now
  const field = event.target
  refuse(field.closest(".money-field, .affix, .seg, .chips, .env-opts") || field)
}, true)

// ---------------------------------------------------------------------------
// Streams and morphs: amounts roll, bars fill, rows arrive and leave
// ---------------------------------------------------------------------------
const AMOUNT = "[data-roll], .onhand, .bal, .pig-bal, .amt, .num, .kv b, .money-figure"
const BAR = ".meter > i, [data-fill]"
const ROW = "li[id], tr[id], .env-card[id], .row[id], [data-row][id], .agroup[id], .arow[id]"
const CARD_OF = ".env-card, .pigslot, li, tr, .loan-card, .card-row"

// A key that survives an element being replaced: its nearest id and its index
// among its siblings of the same kind under that id.
function keyed(root, selector) {
  const out = new Map()
  const scopeOf = (el) => el.closest("[id]")
  const counters = new Map()
  const els = root.matches?.(selector) ? [ root, ...root.querySelectorAll(selector) ] : [ ...root.querySelectorAll(selector) ]
  for (const el of els) {
    if (el.closest(".m-roll")) continue
    // A row without an id in a list that was re-rendered: its position says
    // nothing about which row it was, so it is not compared.
    const row = el.closest("li, tr")
    if (row && !row.id && row !== root) continue
    const scope = scopeOf(el)
    const id = scope?.id || "_"
    const n = counters.get(id) || 0
    counters.set(id, n + 1)
    out.set(`${id}#${n}`, el)
  }
  return out
}

function snapshot(roots) {
  const amounts = new Map(), bars = new Map(), rows = new Set(), texts = new Set()
  for (const root of roots) {
    for (const [ k, el ] of keyed(root, AMOUNT)) amounts.set(k, { text: visibleText(el), roll: rollState(el) })
    for (const [ k, el ] of keyed(root, BAR)) {
      const track = el.parentElement?.getBoundingClientRect().width
      if (track) bars.set(k, el.getBoundingClientRect().width / track)
    }
    if (root.id) rows.add(root.id)
    root.querySelectorAll?.(ROW).forEach(el => rows.add(el.id))
    root.querySelectorAll?.("li:not([id])").forEach(el => texts.add(el.textContent.trim()))
  }
  return { amounts, bars, rows, texts }
}

function settle(before, roots, { announceNew = true, delay = 0 } = {}) {
  const changedCards = new Set()
  for (const root of roots) {
    if (!root?.isConnected) continue
    for (const [ k, el ] of keyed(root, AMOUNT)) {
      const old = before.amounts.get(k)
      if (old === undefined) continue
      const now = visibleText(el)
      // Replaced mid-roll (a partner broadcast, then this form's own streams):
      // carry on from where the first roll started, on its clock.
      if (old.roll) { roll(el, old.roll.fromText, { startAt: old.roll.start }); continue }
      if (old.text === now) continue
      roll(el, old.text, { delay })
      const card = el.closest(CARD_OF)
      if (card) changedCards.add(card)
    }
    for (const [ k, el ] of keyed(root, BAR)) {
      const old = before.bars.get(k)
      if (old !== undefined) fill(el, old, { delay })
    }
    if (announceNew) {
      const fresh = []
      root.querySelectorAll?.(ROW).forEach(el => { if (!before.rows.has(el.id) && el.offsetParent !== null) fresh.push(el) })
      // Rows without ids: new if their words were not there before (only when
      // the list had rows before, so a first render does not light up).
      if (before.texts.size) root.querySelectorAll?.("li:not([id])").forEach(el => { if (!before.texts.has(el.textContent.trim()) && el.offsetParent !== null) fresh.push(el) })
      fresh.slice(0, 8).forEach((el, i) => { enter(el, delay + i * 20); setTimeout(() => highlight(el), delay) })
    }
  }
  setTimeout(() => changedCards.forEach(highlight), delay)
}

// Turbo Streams: wrap each render with a snapshot before and a settle after.
document.addEventListener("turbo:before-stream-render", (event) => {
  const stream = event.target
  const action = stream.getAttribute("action")
  const original = event.detail.render
  const targets = () => [ ...(stream.targetElements || []) ]

  if (action === "remove") {
    event.detail.render = async (s) => {
      const els = targets().filter(el => el.isConnected && el.offsetParent !== null)
      if (els.length && !reduced()) {
        await Promise.all(els.map(el => animate(el, [ { opacity: 1, transform: "none" }, { opacity: 0, transform: "scale(.98)" } ], { d: "--d-2", ease: "in", fill: "forwards" })?.finished.catch(() => {})))
      }
      return original(s)
    }
    return
  }
  if (![ "replace", "update", "append", "prepend", "morph", "before", "after" ].includes(action)) return

  event.detail.render = async (s) => {
    const ids = targets().map(el => el.id).filter(Boolean)
    const parents = action === "before" || action === "after" ? targets().map(el => el.parentElement).filter(Boolean) : targets()
    const before = snapshot(parents)
    const result = await original(s)
    // Replace swaps the element: find the new one by id.
    const after = action === "replace" || action === "morph"
      ? ids.map(id => document.getElementById(id)).filter(Boolean)
      : parents
    const delay = sheetWait()
    settle(before, after, { delay })
    return result
  }
})

// A morph refresh (a partner's change, or a redirect back to the same page).
let morphBefore = null
let morphRects = null
document.addEventListener("turbo:before-render", (event) => {
  // Turbo Drive swaps <body> but keeps <html>, so after signing in (or any
  // visit that changes who is looking) the look would stay the previous
  // page's. Carry the viewer's accent, theme and motion across.
  const next = event.detail.newBody?.ownerDocument?.documentElement
  if (next && next !== document.documentElement) {
    for (const key of [ "accent", "theme", "motion" ]) {
      const value = next.dataset[key]
      if (value && document.documentElement.dataset[key] !== value) document.documentElement.dataset[key] = value
    }
  }

  morphBefore = null
  if (event.detail.renderMethod !== "morph") return
  morphBefore = snapshot([ document.body ])
  morphRects = new Map()
  document.querySelectorAll("[data-env][id], .arow[id]").forEach(el => morphRects.set(el.id, el.getBoundingClientRect()))
})

document.addEventListener("turbo:morph", () => {
  if (!morphBefore) return
  const before = morphBefore, rects = morphRects
  morphBefore = null
  settle(before, [ document.body ])
  flip(rects, { keyOf: (id) => document.getElementById(id) })
})

// ---------------------------------------------------------------------------
// First visit to a page: rows stagger in (20 ms each, eight at most)
// ---------------------------------------------------------------------------
const STAGGER = ".tbl .env-card, .pigslot, main .list > li, main .rows > *, [data-stagger] > *"
const seen = new Set()
document.addEventListener("turbo:load", () => {
  if (document.documentElement.hasAttribute("data-turbo-preview")) return
  const key = location.pathname
  let visited = seen.has(key)
  try {
    const stored = JSON.parse(sessionStorage.getItem("dura:seen") || "[]")
    visited ||= stored.includes(key)
    if (!visited) sessionStorage.setItem("dura:seen", JSON.stringify([ ...stored, key ].slice(-50)))
  } catch (e) {}
  seen.add(key)
  if (visited) return
  stagger(document.querySelectorAll(STAGGER))
})

// ---------------------------------------------------------------------------
// Appearance: the theme and accent cross-fade (a view transition)
// ---------------------------------------------------------------------------
// appearance_controller sets the attribute on <html> on the input itself (a
// Stimulus action). The old value is read on the way down (capture), and on
// the way back up, after the controller has run, it is put back for a moment
// so the browser can capture the old look; the new value is then applied
// inside the transition. No frame renders in between, so nothing flickers.
// Stimulus runs the action on "input" for inputs and "change" for selects.
let lookBefore = null
const rememberLook = (event) => {
  const attr = event.target.dataset?.appearanceAttrParam
  lookBefore = attr ? { attr, value: document.documentElement.dataset[attr] } : null
}
const crossFadeLook = (event) => {
  const before = lookBefore
  lookBefore = null
  if (!before || before.attr === "motion" || !document.startViewTransition || reduced()) return
  if (event.target.dataset?.appearanceAttrParam !== before.attr) return
  const root = document.documentElement, { attr, value: old } = before
  const next = root.dataset[attr]
  if (next === old) return
  if (old === undefined) delete root.dataset[attr]
  else root.dataset[attr] = old
  document.startViewTransition(() => { root.dataset[attr] = next })
}
for (const type of [ "input", "change" ]) {
  document.addEventListener(type, rememberLook, true)
  document.addEventListener(type, crossFadeLook)
}

// ---------------------------------------------------------------------------
// Arrange: rows slide to their new place when moved with the buttons
// ---------------------------------------------------------------------------
document.addEventListener("click", (event) => {
  const button = event.target.closest?.("[data-controller~=arrange] [data-dir], [data-controller~=arrange] [data-gdir], [data-flip] button")
  if (!button || button.disabled) return
  const scope = button.closest("[data-flip]") || button.closest("[data-controller~=arrange]")
  const items = scope.querySelectorAll(scope.dataset.flip || ".arow, .agroup")
  const before = measure(items)
  requestAnimationFrame(() => {
    flip(before, { d: "--d-3", ease: "out" })
    play("tap")
    haptic("tap")
  })
}, true)

// ---------------------------------------------------------------------------
// A sheet link waiting on the server dims softly after 150 ms
// ---------------------------------------------------------------------------
document.addEventListener("click", (event) => {
  const link = event.target.closest?.("a[data-turbo-frame=sheet], button[data-turbo-frame=sheet]")
  if (!link || event.defaultPrevented || event.metaKey || event.ctrlKey) return
  opening?.classList.remove("m-opening")
  opening = link
  link.classList.add("m-opening")
})
for (const type of [ "turbo:frame-render", "turbo:frame-missing", "turbo:fetch-request-error", "turbo:before-visit", "turbo:load" ]) {
  document.addEventListener(type, doneOpening)
}

// ---------------------------------------------------------------------------
// Pull to refresh: the installed app has no browser reload, so the table offers one
// ---------------------------------------------------------------------------
const standalone = matchMedia("(display-mode: standalone)").matches || navigator.standalone === true
if (standalone && "ontouchstart" in window) setupPullToRefresh()

function setupPullToRefresh() {
  const THRESHOLD = 72
  let startY = null, pulled = 0, indicator = null, armed = false

  const ensure = () => {
    if (indicator?.isConnected) return indicator
    indicator = document.createElement("div")
    indicator.className = "m-ptr"
    indicator.setAttribute("aria-hidden", "true")
    indicator.innerHTML = '<svg viewBox="0 0 16 16"><path d="M13.5 8a5.5 5.5 0 1 1-1.6-3.9M12 1.8v2.6H9.4"/></svg>'
    document.body.appendChild(indicator)
    return indicator
  }
  const eligible = () => scrollY <= 0 && document.getElementById("table_header") && !document.querySelector("dialog[open]")

  document.addEventListener("touchstart", (e) => {
    startY = eligible() && e.touches.length === 1 ? e.touches[0].clientY : null
    pulled = 0; armed = false
  }, { passive: true })

  document.addEventListener("touchmove", (e) => {
    if (startY === null) return
    pulled = Math.max(0, e.touches[0].clientY - startY)
    if (pulled <= 4 || scrollY > 0) return
    const el = ensure()
    const p = Math.min(pulled / THRESHOLD, 1.4)
    el.style.opacity = String(Math.min(p, 1))
    el.style.transform = `translateY(${Math.min(pulled * 0.5, 64) - 48}px) rotate(${p * 270}deg)`
    if (!armed && p >= 1) { armed = true; el.classList.add("is-armed"); haptic("tap"); play("tap") }
    else if (armed && p < 1) { armed = false; el.classList.remove("is-armed") }
  }, { passive: true })

  document.addEventListener("touchend", () => {
    if (startY === null) return
    startY = null
    if (!indicator) return
    const el = indicator
    if (armed) {
      el.classList.add("is-loading")
      el.style.transform = "translateY(8px)"
      const finish = () => {
        el.classList.remove("is-loading", "is-armed")
        animate(el, [ { opacity: 1 }, { opacity: 0 } ], { d: "--d-2" })?.finished.then(() => el.remove(), () => el.remove())
        document.removeEventListener("turbo:load", finish)
      }
      document.addEventListener("turbo:load", finish)
      window.Turbo?.visit(location.href, { action: "replace" })
      setTimeout(finish, 6000)
    } else {
      animate(el, [ { opacity: el.style.opacity || 0 }, { opacity: 0 } ], { d: "--d-2" })?.finished.then(() => el.remove(), () => el.remove())
    }
    armed = false
  })
}
