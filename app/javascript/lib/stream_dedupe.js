// The tab that submitted a ledger form renders the change once, from its own
// Turbo Stream response (shared/ledger_success). Ledger::Broadcaster tags the
// same parts in the household broadcast with that fetch's X-Turbo-Request-Id
// as request-id; drop them here when the id is one of this tab's recent
// requests. Other tabs (and other members) don't know the id and render it.
// Turbo does the same for refresh streams only (Session#refresh).
import { Turbo } from "@hotwired/turbo-rails"

document.addEventListener("turbo:before-stream-render", (event) => {
  const id = event.target.getAttribute?.("request-id")
  if (!id || event.target.getAttribute("action") === "refresh") return
  if (Turbo.session.recentRequests?.has(id)) event.preventDefault()
})
