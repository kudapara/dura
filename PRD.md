# Dura: PRD for the Rails build

## 0. How to use this document

You are implementing a production version of the prototype in `envelopes.html`. That file is the reference for look, feel, copy, animations, sounds and interaction flow. Port those faithfully. This document defines what the prototype could not: the data model, multi-household privacy, shared couple accounts, reconciliation, AI, and delivery order.

When this PRD and the prototype disagree, this PRD wins. When this PRD is silent on UI, the prototype wins.

## 1. Product summary

Kitchen Table is a gamified cash envelope budgeting app for households in Zimbabwe, where income arrives electronically (Payoneer, FNB, etc.) but daily spending happens in US dollar cash.

The household's real-world flow is:
1. Electronic money is swapped for physical cash, usually at a cost.
2. The cash is split into labelled physical envelopes (Groceries, Transport, Gas…) and a savings piggy bank.
3. Spending comes out of envelopes. When a seller has no change, cash from one envelope is used to pay for another envelope's expense. This creates an IOU between envelopes that is settled later by moving notes back.

The app mirrors this flow exactly. It also makes it fun with animations, sounds, stamps and piggy milestones, and adds an AI money coach.

**Users:**
- **v1:** Kuda and his wife, sharing one household.
- **v1 launch:** friend couples, each with their own private household.

## 2. Goals and non-goals

**Goals for v1**
- Two or more people share one household and see each other's changes live.
- Households are strictly isolated from each other.
- Every cash movement is recorded in a balanced ledger, so envelope balances are always explainable.
- Physical cash counts can be reconciled against the app.
- Receipts can be photographed and attached.
- An AI coach gives insights from the household's own data only.
- The app is mobile-first and installable as a PWA.

**Non-goals for v1**
- Bank or Payoneer API integrations (amounts are entered manually).
- Native mobile apps.
- Full offline mode (see §11, later phase).
- Multi-currency per household (one currency per household).
- Payments, subscriptions and billing.

## 3. Tech stack (decisions, not suggestions)

- **Framework:** Rails 8.x, Ruby 3.3+.
- **Database:** PostgreSQL.
- **Frontend:** Hotwire (Turbo Drive, Frames, Streams) and Stimulus, with importmap and Propshaft. No React or SPA.
- **Styling:** plain CSS with the prototype's tokens moved into `app/assets/stylesheets`. Keep the light and dark token sets.
- **Background jobs, cache and realtime:** Solid Queue, Solid Cache and Solid Cable.
- **Authentication:** the Rails 8 authentication generator (`bin/rails generate authentication`). Use email and password, plus magic-link sign-in for invited partners.
- **Files:** Active Storage with private S3-compatible storage in production. Use `image_processing` with libvips for receipt variants.
- **AI:** the `ruby_llm` gem. The provider and model are configurable via credentials, defaulting to Anthropic Claude.
- **Testing:** Minitest, fixtures and system tests (Capybara with headless Chrome).
- **Deploy:** Kamal 2.
- **Money:** always store money as integer cents (`bigint`). Never use floats. Add a small `Money` value object or helper. A gem is optional; don't add `money-rails` unless needed.

## 4. Tenancy and privacy

### 4.1 Model
- A `User` has many `Memberships`, and each membership belongs to a `Household`.
- Each membership has a role:
  - `owner`: can manage members and delete the household.
  - `member`: full read and write on money data.
- A user may belong to more than one household. Track the active household in the session, with a switcher shown only if the user has more than one.

### 4.2 Enforcement rules (must hold everywhere)
- `Current.household` is set in a controller concern from the session and verified against the user's memberships on every request.
- Load every tenant record through `Current.household` associations, for example `Current.household.envelopes.find(params[:id])`. Never use `Envelope.find` in controllers.
- Every tenant table has a non-null `household_id` with an index and a foreign key.
- Do not use `default_scope` for tenancy.
- Turbo Stream broadcasts are scoped to a signed per-household stream name, for example `[household, :ledger]`.
- Receipts are served only through an authenticated controller that checks tenancy, which then redirects to a short-lived (5 min) Active Storage URL. There must be no public blob URLs.
- AI calls receive only data from `Current.household` (see §8).
- Encrypt the free-text notes on entries using Active Record Encryption.

### 4.3 Required tests
- Write a test per tenant resource proving that a user from household A gets a 404 for household B's records. This covers index, show, create-with-foreign-ids, update and destroy.
- Prove that a spend cannot reference an envelope ID from another household.
- Prove that the receipt endpoint refuses cross-household access.
- Prove that the AI context builder output contains no records from other households.

### 4.4 Invitations
- An owner invites a partner by email, which creates an `Invitation` with a token and a 7-day expiry.
- The partner accepts via a magic link. This creates the user if needed, then creates the membership.
- An owner can also generate a 6-character join code, valid for 24h, for sharing in person.

## 5. Domain model

### 5.1 Tables

| Model | Key columns |
|---|---|
| `Household` | `name`, `currency_code` (default `USD`), `currency_symbol` (default `$`), `time_zone` (default `Africa/Harare`), `month_start_day` (default 1) |
| `Membership` | `household_id`, `user_id`, `role` |
| `Invitation` | `household_id`, `email`, `token`, `expires_at`, `accepted_at`, `invited_by_id` |
| `Envelope` | `household_id`, `name`, `emoji`, `color`, `kind` (`envelope` / `piggy`), `monthly_budget_cents`, `goal_cents`, `goal_name`, `position`, `archived_at`, `balance_cents` (cached) |
| `FundingSource` | `household_id`, `name` (Payoneer, FNB, Other…), `archived_at` |
| `Entry` | `household_id`, `kind` (`cash_in` / `spend` / `move` / `settle` / `adjustment`), `occurred_at`, `created_by_id`, `note` (encrypted), `reversed_entry_id`, `voided_at` |
| `Posting` | `entry_id`, `household_id`, `account_type`, `account_id`, `amount_cents` (signed) |
| `CashIn` (1:1 detail) | `entry_id`, `funding_source_id`, `electronic_cents`, `cash_cents` |
| `Spend` (1:1 detail) | `entry_id`, `budget_envelope_id`, `cash_envelope_id`, `amount_cents`, `category` (optional) |
| `CashCount` | `household_id`, `envelope_id`, `counted_cents`, `expected_cents`, `entry_id` (the adjustment, if any), `counted_by_id` |
| `Stamp` | `household_id`, `key`, `awarded_at` (unique on household + key) |
| `PiggyMilestone` | `household_id`, `envelope_id`, `goal_cents`, `threshold` (25/50/75/100), `reached_at` |
| `CoachMessage` | `household_id`, `user_id`, `role`, `content`, `tokens`, `created_at` |
| `Insight` | `household_id`, `period_start`, `content`, `generated_at` |

A `Receipt` is attached to `Entry` via `has_one_attached :receipt`.

### 5.2 Ledger (double-entry)

**Accounts.** Postings reference either an `Envelope` or one of these virtual household accounts:
- `external:income`
- `external:expense`
- `external:exchange_cost`
- `external:adjustment`

Use `account_type` = `Envelope` | `External` and `account_id` = the envelope ID or an external key.

**Invariant.** Postings for every entry sum to zero. Enforce this in the model and in a deferred DB constraint trigger (or a check in the service object plus a nightly verifier job).

**Postings per kind:**
- `cash_in`:
  - `external:income` −electronic
  - `external:exchange_cost` +(electronic − cash)
  - each target envelope +split
  - The splits must sum to the cash amount.
- `spend`:
  - `cash_envelope` −amount
  - `external:expense` +amount
- `move` and `settle`:
  - `from` −amount
  - `to` +amount
- `adjustment` (from a cash count):
  - envelope ±difference
  - `external:adjustment` ∓difference

**Budget vs. cash.** Budget usage comes from `Spend.budget_envelope_id`. The physical cash comes from `Spend.cash_envelope_id`. These are deliberately separate.

**IOUs are derived, never stored as balances.**
- `owes(A→B)` = spends where budget=A and cash=B, minus settles from A to B.
- Then net the pairs.
- Implement this in `Ious::Calculator` with one grouped SQL query, plus tests covering partial settles and opposite-direction netting.

**Balances.** `envelopes.balance_cents` is a cache. It is updated inside the same DB transaction as the postings, using `lock!` on the affected envelopes in ID order to avoid deadlocks. The `LedgerVerifyJob` runs nightly and recomputes balances from postings, logging and alerting on any drift.

**Edits and deletes.** Entries are immutable.
- "Undo" creates a reversing entry and marks the original `voided_at`. Both are hidden from the default activity list but visible under "Show undone".
- Editing a spend amount means reverse plus re-create, done in one service call.

**Negative balances** are allowed, because physical reality wins. Show a warning, as the prototype does.

### 5.3 Services (single entry points; controllers call only these)
- `Ledger::RecordCashIn`
- `Ledger::RecordSpend`
- `Ledger::MoveCash`
- `Ledger::Settle`
- `Ledger::Reverse`
- `Ledger::ReconcileCount`

Each service validates tenancy of all referenced IDs, runs in one transaction, broadcasts Turbo Streams after commit, and then enqueues `Gamification::EvaluateJob`.

## 6. Features and acceptance criteria

### F1. Onboarding
- After sign-up, the user creates a household with a name and picks preset envelopes. The prototype list is the default.
- The user sets a piggy goal. Exactly one piggy is created per household.
- The user can invite a partner.
- Offer "Explore with sample data". This creates a separate demo household flagged `demo: true`, which can be deleted in one tap. Never mix demo data into a real household.

### F2. Table (home)
This screen matches the prototype and shows:
- cash in envelopes (excluding the piggy),
- piggy total,
- exchange cost this month,
- IOU strips with Settle buttons,
- the envelope grid with tilt, budget meter and over-budget stamp,
- the piggy card,
- the stamps row,
- the bottom dock.

It updates live via Turbo Streams when the partner records something. Flash a subtle "Tafadzwa added a spend" toast, using the partner's first name.

### F3. Open envelope
- Opening an envelope plays the flap animation and sound, and shows the balance, the month's budget usage and the last 10 entries.
- Actions: Spend, Move cash, Count cash (new), Edit.

### F4. Spend
- Fields: amount, what for, "Whose cash did you hand over?" (defaulting to the same envelope), and an optional receipt via `<input type="file" accept="image/*" capture="environment">`.
- Compress client-side to a long edge of ≤1600px before upload, using Active Storage direct upload.
- When the cash envelope differs from the budget envelope, show the IOU preview text before saving.
- After saving: fly-bill animation, cha-ching sound, over-budget thud when the spend crosses the budget.

### F5. Move cash / feed piggy / settle IOU
- These work as in the prototype.
- A settle defaults to the full IOU but allows a partial amount, capped at the IOU amount.

### F6. Cash in
This works as in the prototype: funding source, electronic amount, cash in hand, live exchange cost and %, split rows with "needs X to cover the month", and the "Fill to budget" and "Rest to piggy" helpers.
- The save button is disabled until the splits equal the cash.
- Funding sources are household-managed. Seed them with Payoneer, FNB and Other.

### F7. Count cash (reconciliation, new)
- From an envelope, the user enters the physically counted amount.
- If it matches, record a `CashCount` with no entry and celebrate ("Counted and correct" stamp progress).
- If it differs, show the difference and require a reason chip: "Forgot to record a spend", "Change not recorded", "Lost", "Found extra", or "Other".
  - The user can either record a missing spend now (opens Spend prefilled) or accept it as an adjustment entry.
- Add a "Count everything" flow from Settings that walks through the envelopes one by one.

### F8. Activity
- Show a reverse-chronological feed, paginated with Turbo Frames lazy loading.
- Filters: envelope, kind, member, month.
- Show receipt thumbnails, which open full size.
- Each row has an Undo action, implemented as a reversal.
- Show who recorded each entry.

### F9. Months and budgets
- A "month" is computed in the household's time zone from `month_start_day`.
- Budgets are per envelope, per month, with no rollover in v1.
- The month summary screen shows budget vs. spent per envelope, exchange cost, and amount saved.

### F10. Gamification
- **Stamps.** Port the prototype stamps:
  - First stuffing
  - Receipt keeper (5)
  - Square deal
  - Piggy halfway
  - Steady month
  - All squared up
- **New stamps:**
  - Counted and correct (3 matching counts)
  - Two-person team (both members recorded entries in the same week)
  - Exchange hawk (a month where exchange cost was < 3%)
- Stamp definitions live in one Ruby registry (`Gamification::Stamps`), each with a `key`, `emoji`, `name` and `earned?(household)` predicate.
- **Piggy milestones** at 25/50/75/100%. Milestones reset when the goal changes.
- **Streak:** consecutive days with at least one entry or count. Display it only and don't nag.
- Celebrations (confetti, fanfare) are triggered client-side by a Turbo Stream `stamp_awarded` or `milestone_reached` action, handled by a Stimulus controller.

### F11. Sound and motion
- Port the Web Audio synth from the prototype into a Stimulus `sound_controller`. Do not use audio files.
- Sound is on by default. The preference is stored per user.
- Respect `prefers-reduced-motion`, as the prototype does.

### F12. AI money coach
See §8.

### F13. Household settings
- Edit the household name, currency symbol and time zone.
- Manage members: invite, remove, transfer ownership.
- Manage envelopes: reorder, archive, color, emoji, budget. An envelope can only be archived at a zero balance.
- Manage funding sources.
- Export all data as CSV (entries with postings) and JSON.
- Delete the household (owner only). This requires typing its name and hard-deletes it, including blobs, via a job.

## 7. Routes (indicative)

```
resource  :session; resource :registration; resources :passwords
resources :invitations, only: [:create, :show] { post :accept }
resource  :join, only: [:new, :create]              # join code
resources :households, only: [:new, :create, :update, :destroy] { post :switch }
scope module: :household do
  root "tables#show"
  resources :envelopes do
    resources :spends, :moves, :cash_counts, only: [:new, :create]
  end
  resources :cash_ins, only: [:new, :create]
  resources :settlements, only: [:new, :create]
  resources :entries, only: [:index, :show] { post :reverse }
  resources :receipts, only: :show
  resource  :piggy, only: [:show, :update]
  resource  :coach, only: [:show] { resources :messages, only: :create }
  resource  :month_summary, only: :show
  resource  :export, only: :show
  resources :memberships, only: [:index, :destroy]
end
```

Forms open as bottom sheets. Use a Turbo Frame `sheet` plus a Stimulus `sheet_controller`, matching the prototype panel.

## 8. AI money coach

### 8.1 Context builder
`Coach::Context.new(household).to_h` returns compact JSON containing:
- household currency and today's date in the household time zone,
- each envelope (name, kind, balance, budget, spent this month, goal),
- the IOUs,
- exchange cost this month and the last 3 months,
- the last 60 days of entries, with notes truncated to 80 chars,
- the last 3 cash count discrepancies.

It must not include user emails or IDs. Use first names only.

### 8.2 Chat
- The Coach screen shows quick prompts (from the prototype) and a free-text input.
- Responses stream into the page. Run the job via Solid Queue and stream with `broadcast_append_to` on a per-user-per-household channel.
- The system prompt is in `app/prompts/coach_system.md`. It should:
  - describe the Zimbabwe cash and exchange context,
  - give plain text answers of ≤120 words with at most 3 points,
  - use the data only and never invent transactions,
  - be honest and kind,
  - give one concrete next step when there is a problem.
- Keep the last 10 messages per user per household as conversation history.

### 8.3 Tools (function calling via ruby_llm)
Give the model read-only tools:
- `spending_by_envelope(month)`
- `entries(envelope, from, to)`
- `affordability(amount, envelope)`, which returns remaining budget and cash and the projected month-end.
- `piggy_projection()`, which estimates the goal date from the average monthly feed.
- `what_we_buy()`, the items the household spends most on, what is due, nice-to-haves and where it could save, with the share of spending that is itemised. `item_purchases(item)`, one item's history and its price at each shop. Both in the chat and the weekly check-in.
- `shopping_lists(list)`, the open shopping lists as the list page shows them (items, claimed and ticked as yes/no, the still-to-buy estimate, what is left in the linked envelope). Chat only: the weekly insight doesn't get it.

These tools are scoped to `Current.household`. The model never writes: changes go through drafted proposals (§8.7).

### 8.4 Weekly insight
- `Coach::WeeklyInsightJob` runs every Monday at 07:00 in the household's time zone.
- It stores an `Insight` that appears as a dismissible card at the top of the Table.

### 8.5 Receipt reading (v1.1, behind a flag)
- After a receipt upload, `Receipts::ExtractJob` sends the image to a vision model.
- The model returns `{total, merchant, date, line_items[]}`.
- Prefill or suggest only. Never auto-change a saved amount without user confirmation.

### 8.6 Guardrails
- Rate limit with `rate_limit` (Rails 8): 30 coach messages per user per day. Make this configurable.
- Log token usage per household.
- If AI is unconfigured or errors, the coach card shows a clear message and the rest of the app is unaffected.

### 8.7 Drafted changes and rich answers (coach actions)
Drafted changes (`CoachProposal`, `Coach::Proposals`):
- The person says what happened or what they want in their own words. The model calls a `propose_<type>` tool; the server resolves names through the household (exact name, the piggy by nickname, or one unambiguous partial match, else it asks), validates the typed payload and adds it to the reply's draft. Nothing is written.
- The reply carries one card ("Needs your OK", Confirm / Not now) listing every drafted line, with the balance before and after where cash moves. Several lines are all-or-nothing.
- A proposal belongs to the household and the asker; only the asker, in that household, can see, confirm or dismiss it (anything else is a 404). Statuses: pending, confirmed, dismissed, expired (24 hours), failed. The payload is encrypted at rest.
- Confirm locks the row, re-validates every line against the household as it is now, and runs the normal services as the confirming user in one transaction, exactly once. A service's error is shown on the card and nothing is applied.
- After confirming, the card says what was done, with the usual Undo for ledger entries and an Open link otherwise. The next question's history includes what became of the card.
- Types (registry in `Coach::Proposals.types`): spend (`Ledger::RecordSpend`), move incl. feed the piggy (`Ledger::MoveCash`), new bill (as the Bills form), savings goal (`Goals::Set`), monthly budget (as the envelope form), the asker's bill reminder timing, items for a shopping list (`Groceries::AddItems`).
- Shopping list items: "add milk, bread and 2 kg rice" or "what I need for spaghetti bolognese for 4" (the model lists the ingredients). The list is the household's only active list, or the one named (strictly, like envelopes; several lists and no name means the model asks). One card line holds up to 20 items, each shown with its quantity, the suggested aisle (`Groceries::Aisles`) and the list's own estimate (`Groceries::PriceHistory`) when one is found, in the household currency. Anything already open on the list is left off and the card says so. Confirm locks the list, leaves off anything added since, and adds the rest through `Groceries::AddItem` (aisles, estimates, validation) with one broadcast; if everything is already there the card fails. A list is never money.
- What a spend bought: "that $10 at the market was tomatoes and onions" drafts `itemise_spend`. The spend is found by amount, with envelope and date to narrow it; confirming runs `Catalogue::Itemise`. It records items against a spend that already exists and never moves money.
- Background work (weekly insight) gets read tools only.

Rich answers (`Coach::Ui`):
- The model asks for a block with the `show` tool: a component from a fixed set (figure, breakdown, bar_chart, progress, envelope_card, bills_due, shopping_list) plus a ref to an earlier tool result (or an envelope name). The server builds the block from that result, so every amount, date and label shown comes from the server. The model's only free text, an optional title, may not contain digits.
- Blocks are stored on the reply, checked again at render, and rendered with ERB partials. Unknown or malformed blocks show their plain-text fallback or nothing. At most 4 per reply.
- Text streams as before; blocks and the card appear when the reply finishes.

## 9. Realtime between partners
- Each household has a `turbo_stream_from household, :ledger` stream on the Table, envelope and activity screens.
- After commit, the ledger services broadcast replacements for:
  - the header totals partial,
  - the IOU strips partial,
  - the affected envelope cards,
  - the piggy card,
  - the prepended activity row.
- Partner toasts are suppressed for the acting user. Pass `created_by_id` and compare it in a Stimulus controller against a `meta` tag for the current user.

## 10. Non-functional requirements
- **Mobile first.** Design for 360–430px widths. Test on Android Chrome, since that is the primary target. Follow the prototype's safe-area handling.
- **PWA.** Enable the Rails 8 manifest and service worker. Make it installable, with app icons and theme colors from the tokens. The service worker caches only assets in v1.
- **Performance.** Table first paint under 1.5s on a mid-range Android phone on 3G. Avoid N+1 queries; add the `bullet` gem in development.
- **Accessibility.** Envelopes are real buttons with labels. Provide visible focus. Animations are decorative and never the only feedback.
- **Security.** Use Brakeman and bundler-audit in CI, strong params, CSP compatible with importmap, a `rack-attack`-style throttle on auth, and session revocation from the account screen.
- **Backups.** Daily Postgres backups and storage bucket versioning.
- **Observability.** Use a structured log for every ledger service call: `household_id`, `entry_id`, kind and amounts.

## 11. Delivery plan

Each milestone ships green CI and system tests for its flows.

1. **Foundation.** Rails 8 app, auth, households, memberships, invitations, join codes, tenancy concern, isolation tests, and the CSS tokens ported.
2. **Ledger core.** Envelopes, funding sources, entries and postings, the six services, IOU calculator, balance cache, verifier job, and unit tests including zero-sum and concurrency (two simultaneous spends on one envelope).
3. **Table UI.** Table, open envelope, spend, move, settle, cash in, piggy, bottom sheets, and the animations and sound ported from the prototype.
4. **Receipts, activity and undo.** Direct uploads, private serving, activity feed with filters, and reversals.
5. **Realtime and reconciliation.** Turbo Stream broa
