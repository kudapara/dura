// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"
import "lib/stream_actions"
import "lib/stream_dedupe"
import "lib/install"
import "lib/interactions"
import "lib/confirm"
import "lib/push"

// Busy state for every Turbo form submission. Turbo already disables the
// submitter while the request is in flight; aria-busy drives the CSS spinner.
document.addEventListener("turbo:submit-start", ({ target }) => target.setAttribute("aria-busy", "true"))
document.addEventListener("turbo:submit-end", ({ target }) => target.removeAttribute("aria-busy"))
