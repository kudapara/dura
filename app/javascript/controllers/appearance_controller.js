import { Controller } from "@hotwired/stimulus"

// Settings > Appearance: a change shows at once. The controller sets
// data-accent / data-theme / data-motion on <html> and the theme-color metas,
// then the form saves in the background (autosubmit), the way the table style
// picker does. The server renders the same attributes on the next page load,
// so there is no flash of the old look.
//
//   <input type="radio" name="accent" value="msasa" data-action="appearance#preview" data-appearance-attr-param="accent">
const THEME_COLORS = { light: "#F6F8FB", dark: "#0A0F17" }

export default class extends Controller {
  preview({ target, params: { attr } }) {
    if (!target.checked && target.type !== "select-one") return
    const value = target.type === "checkbox" ? (target.checked ? target.value : (target.dataset.offValue || "system")) : target.value
    document.documentElement.dataset[attr] = value
    if (attr === "theme") this.themeColor(value)
  }

  themeColor(appearance) {
    const metas = [ ...document.querySelectorAll('meta[name="theme-color"]') ]
    if (appearance === "system") {
      const [ first ] = metas
      metas.slice(1).forEach(m => m.remove())
      first.setAttribute("media", "(prefers-color-scheme: light)")
      first.content = THEME_COLORS.light
      const dark = first.cloneNode()
      dark.setAttribute("media", "(prefers-color-scheme: dark)")
      dark.content = THEME_COLORS.dark
      first.after(dark)
    } else {
      metas.slice(1).forEach(m => m.remove())
      metas[0].removeAttribute("media")
      metas[0].content = THEME_COLORS[appearance]
    }
  }
}
