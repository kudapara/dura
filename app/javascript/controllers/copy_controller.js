import { Controller } from "@hotwired/stimulus"
import { toast } from "lib/fx"

export default class extends Controller {
  static targets = [ "source" ]

  async copy() {
    try {
      await navigator.clipboard.writeText(this.sourceTarget.value)
      toast("Copied")
    } catch {
      this.sourceTarget.select()
    }
  }
}
