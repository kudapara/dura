import { Controller } from "@hotwired/stimulus"
import { canPrompt, installed, prompt } from "lib/install"

// The app shell on <body> (layouts/application, shared/_command):
// - keyboard shortcuts: S spend, C cash in, M move, G then T/P/M/A/B/S to
//   go somewhere, / or Ctrl/Cmd+K for the quick-jump palette, ? for the list.
//   They wait while you type in a field, while a dialog is open, and when a
//   modifier other than Ctrl/Cmd+K is held.
// - the palette: a combobox over a listbox, filtered as you type, arrows to
//   move, Enter to go. Sheet destinations open in the sheet.
// - the Install entry in the person's menu.
const GO = { t: "/", p: "/plan", m: "/money", a: "/entries", b: "/bills", s: "/settings" }
const SHEETS = { s: "/spends/new", c: "/cash_ins/new", m: "/moves/new" }

export default class extends Controller {
  static targets = [ "palette", "query", "results", "empty", "shortcuts", "install" ]

  connect() {
    this.refreshInstall = () => this.installTargets.forEach(t => { t.hidden = installed() })
    this.refreshInstall()
    document.addEventListener("dura:installed", this.refreshInstall)
  }

  disconnect() {
    document.removeEventListener("dura:installed", this.refreshInstall)
    clearTimeout(this.chordTimer)
  }

  key(event) {
    if (event.defaultPrevented || event.isComposing) return
    const k = event.key
    const mod = event.metaKey || event.ctrlKey
    if (mod && !event.altKey && k.toLowerCase() === "k") {
      if (this.anotherDialogOpen(this.paletteTarget)) return
      event.preventDefault()
      this.paletteTarget.open ? this.paletteTarget.close() : this.openPalette()
      return
    }
    if (mod || event.altKey || this.typing(event.target) || this.anotherDialogOpen()) return

    if (this.chord) {
      this.chord = false
      clearTimeout(this.chordTimer)
      const path = GO[k.toLowerCase()]
      if (path) { event.preventDefault(); this.go(path) }
      return
    }
    if (k === "g" || k === "G") {
      this.chord = true
      this.chordTimer = setTimeout(() => { this.chord = false }, 1200)
      return
    }
    if (k === "/") { event.preventDefault(); this.openPalette(); return }
    if (k === "?") { event.preventDefault(); this.openShortcuts(); return }
    const sheet = SHEETS[k.toLowerCase()]
    if (sheet && !event.shiftKey && document.getElementById("sheet")) {
      event.preventDefault()
      this.openSheet(sheet)
    }
  }

  // ---------- helpers ----------
  typing(el) {
    if (!el || el === document.body) return false
    if (el.isContentEditable) return true
    const tag = el.tagName
    if (tag === "TEXTAREA" || tag === "SELECT") return true
    if (tag === "INPUT") return !/^(checkbox|radio|button|submit|reset|range|color|file)$/i.test(el.type)
    return false
  }

  anotherDialogOpen(except) {
    return [ ...document.querySelectorAll("dialog[open], .tour-overlay, [popover]:popover-open") ].some(d => d !== except)
  }

  go(path) {
    window.Turbo ? window.Turbo.visit(path) : (window.location.href = path)
  }

  openSheet(url) {
    // A real link click, so the sheet remembers its opener and Turbo routes it into the frame.
    const a = document.createElement("a")
    a.href = url
    a.dataset.turboFrame = "sheet"
    a.hidden = true
    document.body.append(a)
    a.click()
    a.remove()
  }

  // ---------- palette ----------
  openPalette() {
    const dialog = this.paletteTarget
    if (dialog.open) return
    this.queryTarget.value = ""
    this.filter()
    dialog.showModal()
    this.queryTarget.focus()
  }

  paletteClosed() {
    this.queryTarget.value = ""
  }

  backdrop(event) {
    if (event.target === event.currentTarget) event.currentTarget.close()
  }

  get options() {
    return [ ...this.resultsTarget.querySelectorAll("[role=option]") ]
  }

  get visibleOptions() {
    return this.options.filter(o => !o.hidden)
  }

  filter() {
    const words = this.queryTarget.value.trim().toLowerCase().split(/\s+/).filter(Boolean)
    const groups = new Set()
    this.options.forEach(o => {
      const hay = o.dataset.search
      const show = words.every(w => hay.includes(w))
      o.hidden = !show
      if (show) groups.add(o.dataset.group)
    })
    this.resultsTarget.querySelectorAll(".palette-group").forEach(g => { g.hidden = !groups.has(g.dataset.group) })
    this.emptyTarget.hidden = groups.size > 0
    this.select(this.visibleOptions[0])
  }

  select(option) {
    this.options.forEach(o => o.setAttribute("aria-selected", o === option ? "true" : "false"))
    if (option) {
      this.queryTarget.setAttribute("aria-activedescendant", option.id)
      option.scrollIntoView({ block: "nearest" })
    } else {
      this.queryTarget.removeAttribute("aria-activedescendant")
    }
    this.current = option
  }

  hover(event) {
    const option = event.currentTarget
    if (option !== this.current) this.select(option)
  }

  paletteKey(event) {
    const list = this.visibleOptions
    const i = list.indexOf(this.current)
    if (event.key === "ArrowDown") { event.preventDefault(); this.select(list[(i + 1) % list.length]) }
    else if (event.key === "ArrowUp") { event.preventDefault(); this.select(list[(i - 1 + list.length) % list.length]) }
    else if (event.key === "Home") { event.preventDefault(); this.select(list[0]) }
    else if (event.key === "End") { event.preventDefault(); this.select(list[list.length - 1]) }
    else if (event.key === "Enter" && this.current) { event.preventDefault(); this.open(this.current) }
  }

  choose(event) {
    this.open(event.currentTarget)
  }

  open(option) {
    const { url, sheet } = option.dataset
    this.paletteTarget.close()
    if (sheet === "1" && document.getElementById("sheet")) this.openSheet(url)
    else this.go(url)
  }

  // ---------- shortcuts dialog ----------
  openShortcuts() {
    document.getElementById("app-menu")?.hidePopover?.()
    if (!this.shortcutsTarget.open) this.shortcutsTarget.showModal()
  }

  // ---------- install ----------
  async install() {
    document.getElementById("app-menu")?.hidePopover?.()
    if (canPrompt()) await prompt()
    else this.go("/settings#install")
  }
}
