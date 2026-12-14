import { Turbo } from "@hotwired/turbo-rails"

// Every data-turbo-confirm in the app (archive, delete, remove, revoke, sign
// out of other devices, leave, undo) asks here instead of the browser's
// confirm(): the sheet's centred dialog variant (sheets.css, dialog.sheet
// [data-variant=dialog]), so a confirmation looks and moves like every other
// short choice. The confirming button repeats the action's own words
// ("Archive", "Revoke") and is red when the action destroys something.
//
//   button_to "Archive", path, form: { data: { turbo_confirm: "Archive Rent? Its history stays." } }

const DESTRUCTIVE = /\b(delete|remove|archive|revoke|leave|close|discard|cancel|sign out|forgive)\b/i

function labelFor(element, submitter) {
  const source = submitter || element?.querySelector?.("button[type=submit], [type=submit]") || element
  const text = (source?.getAttribute?.("aria-label") && source.textContent.trim() === "" ? source.getAttribute("aria-label") : source?.textContent || "")
    .replace(/\s+/g, " ").trim()
  // "Archive Rent" from an icon button's aria-label: keep the verb.
  const label = text.length > 24 ? text.split(" ")[0] : text
  return label || "Continue"
}

function dangerous(element, submitter, label) {
  const source = submitter || element?.querySelector?.("[type=submit]")
  return source?.classList?.contains("danger") || DESTRUCTIVE.test(label)
}

export function confirmDialog(message, { confirmLabel = "Continue", danger = false } = {}) {
  return new Promise((resolve) => {
    const dialog = document.createElement("dialog")
    dialog.className = "sheet confirm-dialog"
    dialog.dataset.variant = "dialog"
    dialog.setAttribute("aria-labelledby", "confirm-title")
    dialog.setAttribute("aria-describedby", "confirm-message")

    const [ title, ...rest ] = String(message).split(/(?<=\?)\s+/)
    dialog.innerHTML = `
      <div class="confirm-bd">
        <h2 id="confirm-title"></h2>
        <p id="confirm-message" class="hint"></p>
        <div class="confirm-acts">
          <button type="button" class="btn" value="cancel"></button>
          <button type="button" class="btn pri${danger ? " danger" : ""}" value="ok"></button>
        </div>
      </div>`
    dialog.querySelector("h2").textContent = title
    const more = dialog.querySelector("#confirm-message")
    if (rest.length) more.textContent = rest.join(" ")
    else more.remove(), dialog.removeAttribute("aria-describedby")
    const ok = dialog.querySelector("[value=ok]")
    ok.textContent = confirmLabel
    // "Cancel request?" / "Cancel": two Cancels would be a riddle.
    dialog.querySelector("[value=cancel]").textContent = /^cancel\b/i.test(confirmLabel) ? "Keep it" : "Cancel"

    let answered = false
    const finish = (value) => {
      if (answered) return
      answered = true
      resolve(value)
      dialog.close()
      // Let the closing transition (sheets.css) play, then tidy up.
      setTimeout(() => dialog.remove(), 400)
    }
    dialog.addEventListener("click", (event) => {
      const button = event.target.closest("button")
      if (button) finish(button.value === "ok")
      else if (event.target === dialog) finish(false) // the backdrop
    })
    dialog.addEventListener("cancel", (event) => { event.preventDefault(); finish(false) })

    // The menu that offered the action has done its job.
    document.querySelectorAll(":popover-open").forEach(m => { try { m.hidePopover() } catch {} })
    document.querySelectorAll("details.more-menu[open]").forEach(d => d.removeAttribute("open"))
    document.body.appendChild(dialog)
    dialog.showModal()
    // lib/interactions.js plays the open cue for every dialog that opens.
    // The safe answer has focus: Enter never destroys by accident.
    dialog.querySelector("[value=cancel]").focus()
  })
}

Turbo.config.forms.confirm = (message, element, submitter) => {
  const confirmLabel = labelFor(element, submitter)
  return confirmDialog(message, { confirmLabel, danger: dangerous(element, submitter, confirmLabel) })
}
