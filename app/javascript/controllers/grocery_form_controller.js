import { Controller } from "@hotwired/stimulus"

// Suggests an aisle while an item name is typed, from the same local keyword
// map the server uses (Groceries::Aisles, handed over as JSON). Once the
// person picks an aisle themselves, their choice stays.
export default class extends Controller {
  static targets = [ "name", "aisle" ]
  static values = { keywords: Object }

  suggest() {
    if (this.picked) return
    this.aisleTarget.value = this.match(this.nameTarget.value)
  }

  pick() {
    this.picked = this.aisleTarget.value !== ""
  }

  match(name) {
    const text = ` ${name.toLowerCase().replace(/[^\p{L}\p{N}\- ]+/gu, " ").replace(/\s+/g, " ").trim()} `
    let best = null
    for (const [aisle, words] of Object.entries(this.keywordsValue)) {
      for (const word of words) {
        const escaped = word.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
        if (new RegExp(` ${escaped}(s|es)? `).test(text) && (!best || word.length > best[1])) best = [aisle, word.length]
      }
    }
    return best ? best[0] : ""
  }
}
