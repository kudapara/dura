import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"
import { Turbo } from "@hotwired/turbo-rails"
import { confirmDialog } from "lib/confirm"

// The Arrange page. Envelopes: drag by the handle, within a group or into
// another one, or move one step with the up/down buttons (keyboard and screen
// readers); at the top of a group "up" moves into the group above, at the
// bottom "down" into the next one ("Other" counts as the last). Groups: drag
// by their handle or use their own arrows. Nothing about order or membership
// is saved until Done submits the whole arrangement (BRIEF R10); this
// controller keeps the hidden fields named for wherever each row ends up.
// Making, renaming and deleting a group save at once through their own forms.
// No settle animation under reduced motion (R13).
export default class extends Controller {
  static targets = [ "form", "groups", "section", "list", "other", "status" ]

  connect() {
    this.still = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.sortables = new Map()
    this.listTargets.forEach(list => this.sortList(list))
    if (this.hasGroupsTarget) {
      this.groupSortable = Sortable.create(this.groupsTarget, {
        ...this.dragOptions, handle: ".ggrip", draggable: ".agroup",
        onEnd: ({ item }) => { this.changed(); this.announceGroup(item) }
      })
    }
    this.ready = true
    this.changed()
    this.baseline = this.serialize()
  }

  disconnect() {
    this.sortables.forEach(sortable => sortable.destroy())
    this.sortables.clear()
    this.groupSortable?.destroy()
    this.ready = false
  }

  // A group made just now (Turbo Stream append): it is already saved, last,
  // empty, so a clean page stays clean.
  sectionTargetConnected(section) {
    if (!this.ready) return
    const clean = this.serialize(section) === this.baseline
    this.changed()
    if (clean) this.baseline = this.serialize()
    requestAnimationFrame(() => document.getElementById("new-group-name")?.focus())
  }

  listTargetConnected(list) { if (this.ready) this.sortList(list) }

  listTargetDisconnected(list) {
    this.sortables?.get(list)?.destroy()
    this.sortables?.delete(list)
  }

  // --- envelopes -----------------------------------------------------------

  up(event) { this.step(event, -1) }
  down(event) { this.step(event, 1) }

  step(event, direction) {
    event.preventDefault() // JS moves in place; the submit is the no-JS path
    const row = event.currentTarget.closest("li")
    const lists = this.lists
    const b = lists.indexOf(row.parentElement)
    const other = direction < 0 ? row.previousElementSibling : row.nextElementSibling
    if (other) direction < 0 ? other.before(row) : other.after(row)
    else if (direction < 0 && b > 0) lists[b - 1].append(row)
    else if (direction > 0 && b < lists.length - 1) lists[b + 1].prepend(row)
    else return
    this.changed()
    this.keepFocus(row, "dir", direction)
    this.announce(row)
  }

  // --- groups --------------------------------------------------------------

  groupUp(event) { this.groupStep(event, -1) }
  groupDown(event) { this.groupStep(event, 1) }

  groupStep(event, direction) {
    event.preventDefault()
    const section = event.currentTarget.closest(".agroup")
    const other = direction < 0 ? section.previousElementSibling : section.nextElementSibling
    if (!other) return
    direction < 0 ? other.before(section) : other.after(section)
    this.changed()
    this.keepFocus(section.querySelector(".ahead"), "gdir", direction)
    this.announceGroup(section)
  }

  // The name field belongs to the group's rename form (form="rename-group-N").
  rename({ currentTarget: input }) { input.form?.requestSubmit() }

  groupRenamed({ target: form, detail }) {
    if (!detail.success) return
    const section = this.section(form.dataset.groupId)
    if (!section) return
    section.dataset.name = section.querySelector(".gname").value.trim().replace(/\s+/g, " ")
    this.label(section)
  }

  // Deleted on the server: its envelopes are ungrouped there, so move them to
  // "Other" here too, keeping any moves not yet saved.
  groupDeleted({ target: form, detail }) {
    if (!detail.success) return
    const section = this.section(form.dataset.groupId)
    if (!section) return
    const clean = !this.dirty
    const other = this.otherTarget.querySelector(".arrange-list")
    section.querySelectorAll(".arow").forEach(row => other.append(row))
    section.remove()
    document.getElementById(`group-forms-${form.dataset.groupId}`)?.remove()
    this.changed()
    if (clean) this.baseline = this.serialize()
    this.otherTarget.querySelector("h3")?.focus()
  }

  // --- leaving -------------------------------------------------------------

  submitting() { this.submitted = true }

  leave(event) {
    if (this.submitted || !this.dirty) return
    event.preventDefault()
    const href = event.currentTarget.href
    confirmDialog("Leave without saving? The new order is lost.", { confirmLabel: "Leave", danger: true }).then(ok => {
      if (!ok) return
      this.submitted = true
      Turbo.visit(href)
    })
  }

  get dirty() { return this.ready && this.serialize() !== this.baseline }

  // --- bookkeeping ---------------------------------------------------------

  changed() {
    this.renumber()
    this.refresh()
  }

  // Name every hidden id for the Done form: groups[i][id], groups[i][envelope_ids][]
  // and ungrouped_envelope_ids[]; with no groups at all, the flat envelope_ids[].
  renumber() {
    const sections = this.sectionTargets
    sections.forEach((section, i) => {
      section.querySelector("[data-role=group-id]").name = `groups[${i}][id]`
      this.idInputs(section).forEach(input => { input.name = `groups[${i}][envelope_ids][]` })
    })
    const flat = sections.length === 0
    this.idInputs(this.otherTarget).forEach(input => { input.name = flat ? "envelope_ids[]" : "ungrouped_envelope_ids[]" })
    this.element.classList.toggle("has-groups", !flat)
  }

  refresh() {
    const lists = this.lists
    lists.forEach((list, b) => {
      const rows = this.rowsOf(list)
      rows.forEach((row, i) => {
        row.querySelector("[data-dir=up]").disabled = b === 0 && i === 0
        row.querySelector("[data-dir=down]").disabled = b === lists.length - 1 && i === rows.length - 1
      })
    })
    const sections = this.sectionTargets
    sections.forEach((section, i) => {
      section.querySelector("[data-gdir=up]").disabled = i === 0
      section.querySelector("[data-gdir=down]").disabled = i === sections.length - 1
    })
  }

  serialize(except = null) {
    const ids = el => this.rowsOf(el.querySelector(".arrange-list")).map(row => row.id)
    const groups = this.sectionTargets.filter(s => s !== except).map(s => [ s.dataset.groupId, ids(s) ])
    return JSON.stringify([ ...groups, [ "other", ids(this.otherTarget) ] ])
  }

  label(section) {
    const name = section.dataset.name
    section.querySelector("[data-gdir=up]").setAttribute("aria-label", `Move the ${name} group up`)
    section.querySelector("[data-gdir=down]").setAttribute("aria-label", `Move the ${name} group down`)
    section.querySelector(".gdel").setAttribute("aria-label", `Delete the ${name} group`)
    const form = document.getElementById(`delete-group-${section.dataset.groupId}`)
    form?.setAttribute("data-turbo-confirm", `Delete the ${name} group? Envelopes in it move to Other. None are deleted.`)
  }

  // Keep focus on the arrow that was pressed, or its twin once at an end.
  keepFocus(scope, attr, direction) {
    const pressed = scope.querySelector(`[data-${attr}=${direction < 0 ? "up" : "down"}]`)
    const twin = scope.querySelector(`[data-${attr}=${direction < 0 ? "down" : "up"}]`)
    ;(pressed.disabled ? twin : pressed).focus()
  }

  announce(row) {
    if (!this.hasStatusTarget) return
    const rows = this.rowsOf(row.parentElement)
    const section = row.closest(".agroup:not(.aother)")
    const where = this.sectionTargets.length ? `in ${section?.dataset.name || "Other"}, ` : ""
    this.statusTarget.textContent = `${row.dataset.name}, ${where}${rows.indexOf(row) + 1} of ${rows.length}`
  }

  announceGroup(section) {
    if (!this.hasStatusTarget) return
    const sections = this.sectionTargets
    this.statusTarget.textContent = `${section.dataset.name} group, ${sections.indexOf(section) + 1} of ${sections.length}`
  }

  sortList(list) {
    if (this.sortables.has(list)) return
    this.sortables.set(list, Sortable.create(list, {
      ...this.dragOptions, group: "envelopes", handle: ".grip", draggable: ".arow",
      onEnd: ({ item }) => { this.changed(); this.announce(item) }
    }))
  }

  get dragOptions() {
    return {
      forceFallback: true, // pointer-driven drag on every browser, not HTML5 DnD
      fallbackOnBody: true, // the lifted copy floats above the page, unclipped
      animation: this.still ? 0 : 150,
      ghostClass: "is-ghost", // the gap where it will land
      chosenClass: "is-chosen",
      fallbackClass: "is-dragging" // the lifted copy under the finger
    }
  }

  get lists() {
    return [ ...this.sectionTargets.map(s => s.querySelector(".arrange-list")), this.otherTarget.querySelector(".arrange-list") ]
  }

  section(id) { return this.sectionTargets.find(s => s.dataset.groupId === String(id)) }
  rowsOf(list) { return Array.from(list.querySelectorAll(":scope > .arow")) }
  idInputs(scope) { return scope.querySelectorAll(".arow input[type=hidden]") }
}
