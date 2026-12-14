import { Controller } from "@hotwired/stimulus"

// Settings > Household: "Use this device's zone". Shown only when the device's
// zone is one the list offers and differs from the saved one. Picking it fires
// change, so the form saves the way any other field does.
export default class extends Controller {
  static targets = [ "select", "use", "field" ]

  connect() {
    // Onboarding: a hidden field takes the device's zone as the default.
    if (this.hasFieldTarget && !this.fieldTarget.value) this.fieldTarget.value = this.deviceZone() || ""
    if (!this.hasUseTarget) return
    const zone = this.deviceZone()
    const offered = zone && [ ...this.selectTarget.options ].some((o) => o.value === zone)
    this.useTarget.hidden = !offered || this.selectTarget.value === zone
    if (offered) this.useTarget.textContent = `Use this device's zone (${zone.replace(/_/g, " ")})`
  }

  useDevice() {
    this.selectTarget.value = this.deviceZone()
    this.selectTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.useTarget.hidden = true
  }

  deviceZone() {
    try { return Intl.DateTimeFormat().resolvedOptions().timeZone } catch { return null }
  }
}
