# Dura API (v1)

A JSON API for apps, scripts and AI agents. It does what a member does in the
app: read the table, record spends, cash in, move cash, square up IOUs, count
cash, scan receipts, and undo. Every write goes through the same ledger
services as the web app, so balances, IOUs, stamps and the live update on your
partner's phone behave exactly the same.

The quickest way to use it is the CLI: [docs/cli.md](cli.md).

## Basics

- Base URL: `https://<your Dura host>/api/v1`
- JSON in, JSON out. Send `Content-Type: application/json` (multipart only for
  file uploads).
- Success: `{ "data": ..., "meta": ... }` (`meta` only on lists).
- Failure: `{ "error": { "code": "...", "message": "...", "details": {...} } }`.
  The message is written for people; show it as is.

## Authentication

Every request except `POST /tokens` needs a bearer token:

```
Authorization: Bearer dura_3fV9...
```

Get a token one of two ways:

1. **Account screen** (Settings → Your account → Apps and agents → Create a
   token). The best way to hand a token to an agent: no password changes hands.
   Name it after what will use it ("Hermes assistant").
2. **Email and password**:

   ```
   POST /api/v1/tokens
   { "email_address": "you@example.com", "password": "...", "name": "My script" }
   → 201 { "data": { "id": 15, "name": "My script", "token": "dura_...", "created_at": "...", "user": {...} } }
   ```

The token is shown once. Dura stores only its SHA-256. Tokens don't expire;
revoke them from the account screen (they're listed under "Apps and agents")
or with `DELETE /tokens/current` / `DELETE /tokens/:id`. A token acts as its
user, in every household that user belongs to.

## Households

Users can belong to more than one household (and a sample one). Everything
else lives under `/households/:household_id/...`. A household you're not a
member of, or any record outside your household, is a `404`, never a `403`.

### Private pockets

Each user can have one **private pocket**: a solo book only they can see (an
allowance, say). It is a household like any other in the API, marked
`"private": true` in `GET /households`, `GET /households/:id` and `GET /me`.
Because a token acts as its owner, only the owner's tokens ever see it;
for anyone else it's a `404`, like any household they're not in. A pocket has
no members to manage (`GET .../members` is a `404`) and can't pay allowances.
Clients should not pick a private pocket as a default household.

## Money

- Every amount comes back as a pair: integer cents and a display string in the
  household's currency: `"balance_cents": 5050, "balance": "$50.50"`.
- Amounts you send are **currency units**: `"amount": "74.99"`, `74.99` and
  `"R74.99"` are all seventy-four and change. **`12` means twelve, not twelve
  cents.** To send cents, use the `_cents` field instead: `"amount_cents": 7499`
  (must be an integer).

## Dates

`occurred_at` (optional on most writes) takes ISO 8601: a date
(`"2026-10-09"`, recorded at noon in the household's time zone) or a time
(`"2026-10-09T14:30:00+02:00"`). Backdating is fine (importing history); the
future isn't. Months (`month=2026-10`) start on the household's
`month_start_day`.

## Safe retries: Idempotency-Key

Send `Idempotency-Key: <unique string>` with any POST/PATCH/PUT/DELETE. If the
connection drops and you retry with the same key, Dura replays the first answer
(header `Idempotent-Replayed: true`) instead of recording the spend twice.

- Keys are per user and last 24 hours.
- Same key, different request: `422 idempotency_key_reused`.
- Same key while the first request is still running: `409 idempotency_key_in_progress`.
- Writes the ledger refuses (`ledger_error`, `invalid`, `not_found`,
  `arrangement_stale`, `invalid_envelope_ids`) and server
  errors release the key, so you can fix the request and retry with it.

Agents should derive the key from what they're recording, e.g.
`receipt-<file hash>-line-3`. The CLI adds a random key per command and reuses
it on its own retries.

## Status codes

| Status | `error.code` | When |
|---|---|---|
| 200 / 201 | | OK / created |
| 204 | | Deleted, no body |
| 400 | `parameter_missing`, `bad_request` | Missing field, unparseable amount or date |
| 401 | `unauthorized`, `invalid_credentials` | No/invalid/revoked token; wrong password |
| 403 | `owner_only` | Owner-only action |
| 403 | `consent_required` | The account hasn't agreed to Dura's terms yet (or the text changed). Open `/consent` in a browser, then retry. `/me` and `/tokens` still work. |
| 404 | `not_found`, `route_not_found` | Not in your household, or no such endpoint |
| 409 | `idempotency_key_in_progress` | See above |
| 409 | `arrangement_stale` | Envelope or group order: the envelopes (or groups) changed since you read them |
| 422 | `ledger_error` | The ledger refused it ("Splits add up to $90 but you have $100 in cash.") |
| 422 | `invalid` | Validation failed (`details` per field) |
| 422 | `idempotency_key_reused`, `not_editable` | See above / not a live spend |
| 422 | `invalid_envelope_ids` | Envelope or group order: an id that isn't one of this household's active envelopes or groups |
| 429 | `rate_limited`, `daily_limit` | Too many requests (600 per 5 minutes per token) / receipt scans per day |

## Endpoints

### Tokens and you

| Method | Path | |
|---|---|---|
| POST | `/tokens` | Sign in, get a token (no auth). Body: `email_address`, `password`, `name` |
| GET | `/tokens` | Your API tokens (never the token values) |
| DELETE | `/tokens/current` | Revoke the token making the request |
| DELETE | `/tokens/:id` | Revoke one of your tokens |
| GET | `/me` | You and your households |

### Household

| Method | Path | |
|---|---|---|
| GET | `/households` | Households you belong to, with your role and `private` (your private pocket) |
| GET | `/households/:id` | **The table**: totals, every envelope (balance, budget, spent, needs), IOUs, receipts to check, streak |
| GET | `/households/:hid/members` | People in the household (first name, role) |
| GET | `/households/:hid/month_summary?month=YYYY-MM` | Budget vs spent per envelope, exchange cost, saved |
| GET | `/households/:hid/ious` | Which envelope owes which |

### Envelopes

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/envelopes?include_archived=true` | |
| GET | `/households/:hid/envelopes/:id` | Envelope + its 10 most recent entries |
| POST | `/households/:hid/envelopes` | `name`, `emoji`, `color` (`#RRGGBB`), `monthly_budget`, `group_id` |
| PATCH | `/households/:hid/envelopes/:id` | same fields (`group_id: null` takes it out of its group); piggy also `goal`, `goal_name` (never a group) |
| DELETE | `/households/:hid/envelopes/:id` | Archive. Only at a zero balance (move its cash first); history stays |
| PUT | `/households/:hid/envelopes/order` | `envelope_ids`: every active envelope, top to bottom. See below |

**Envelope order** is the same for everyone in the household. Send the whole
list of active envelopes (not the piggy bank, which stays pinned at the end):
`PUT /households/:hid/envelopes/order {"envelope_ids": [4, 1, 3, 2]}`. The
answer is `200` with the envelopes in their new order (`position` 1..n), and
everyone's open table refreshes. If an envelope was added or archived since
you read the list, it's `409 arrangement_stale` and nothing is written;
`details.envelope_ids` has the current order to start again from. Ids from
another household, the piggy, repeats or non-ids are `422 invalid_envelope_ids`.
How the table looks (scattered, neat, list, groups) is a per-person setting in
the web app and isn't part of the API.

### Envelope groups

Named sections of the table (Bills, Kids, Fun), the same for everyone in the
household. An envelope is in at most one group; the piggy bank never is.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/envelope_groups` | Groups in order, each with `envelope_ids` |
| GET | `/households/:hid/envelope_groups/:id` | |
| POST | `/households/:hid/envelope_groups` | `name` (1-30 characters, unique in the household, any case). New groups go last, empty |
| PATCH | `/households/:hid/envelope_groups/:id` | `name` |
| DELETE | `/households/:hid/envelope_groups/:id` | Delete the group. Its envelopes become ungrouped; none are deleted or archived. The answer lists them in `ungrouped_envelope_ids` |
| PUT | `/households/:hid/envelope_groups/order` | The whole arrangement. See below |

Put an envelope in a group with `PATCH /households/:hid/envelopes/:id
{"group_id": 3}` (`null` takes it out). To reorder groups, or move several
envelopes at once, send the whole arrangement in one request:

```json
PUT /households/:hid/envelope_groups/order
{"groups": [{"id": 3, "envelope_ids": [7, 2]}, {"id": 5, "envelope_ids": []}],
 "ungrouped_envelope_ids": [4, 1]}
```

Every group and every active envelope (not the piggy) must appear exactly once.
Groups take the order given; envelopes are numbered top to bottom through the
groups and then the ungrouped ones, so `position` (the order the other table
styles show) follows the groups. The answer is `200` with `groups` and
`ungrouped_envelope_ids`, and everyone's open table refreshes. If an envelope
or group was added, archived or deleted since you read them, it's
`409 arrangement_stale` and nothing is written; `details` has the current
`envelope_ids` and `group_ids`. Ids from another household, the piggy, repeats
or non-ids are `422 invalid_envelope_ids`. Another household's group in
`group_id` or in a group path is a `404`.

### Recording money

| Method | Path | Body |
|---|---|---|
| POST | `/households/:hid/spends` | `envelope_id` (budget it counts against), `amount`, `note`, `paid_from_envelope_id` (whose cash paid; a different envelope creates an IOU), `category`, `occurred_at`, `receipt` (image, multipart) |
| POST | `/households/:hid/cash_ins` | `cash`, `electronic` (what left the bank; defaults to `cash`; the difference is exchange cost), `funding_source_id` (defaults to the first), `splits`, `note`, `occurred_at` |
| POST | `/households/:hid/moves` | `from_envelope_id`, `to_envelope_id`, `amount`, `note`, `occurred_at`. Feed the piggy by moving to it |
| POST | `/households/:hid/settlements` | `debtor_envelope_id`, `creditor_envelope_id`, `amount` (omit to settle the whole IOU) |
| POST | `/households/:hid/cash_counts` | `envelope_id`, `counted`, `reason` (needed if it doesn't match: `forgot_spend`, `change_not_recorded`, `lost`, `found_extra`, `other`) |
| POST | `/households/:hid/allowances` | `member_id` (who gets it; must be in the household), `amount`, `envelope_id` (budget it counts against), `paid_from_envelope_id` (whose cash; defaults to `envelope_id`), `note`, `occurred_at` |

`splits` is a list, `[{ "envelope_id": 1, "amount": "60" }, { "envelope_id": 6, "amount_cents": 4000 }]`,
or an object keyed by envelope id, `{ "1": "60", "6": "40" }`. Splits must add up to `cash`.

An **allowance** records a spend in the household (`category: "allowance"`,
note `Allowance → Kuda`) and, in the same transaction, puts the same amount
into the member's private pocket as a cash-in (creating the pocket the first
time). The answer shows the household side only, plus
`allowance: { member_id, first_name, amount(_cents) }`. Undoing the spend
(`POST .../entries/:id/reverse`) also takes the cash back out of the pocket;
the pocket can't undo its half on its own, and an allowance can't be edited
(`PATCH` is a `422`): undo it and pay it again. Allowances are `404` from a
private pocket or the sample household (sample money never reaches a real book).

Writes answer `201` with the entry and the envelopes it touched, with their new balances:

```json
{ "data": {
  "entry": { "id": 18, "kind": "spend", "summary": "Spent $74.99 from Groceries: Peanut butter", ... },
  "envelopes": [ { "id": 1, "name": "Groceries", "balance_cents": 1001, "balance": "$10.01", ... } ]
} }
```

### Activity

| Method | Path | |
|---|---|---|
| GET | `/households/:hid/entries` | Newest first. Filters: `envelope_id`, `kind` (`cash_in`, `spend`, `move`, `settle`, `adjustment`), `member_id`, `month=YYYY-MM`, `since`, `until`, `include_undone=true`. Pages: `page`, `per_page` (max 100); `meta.next_page` is null on the last page |
| GET | `/households/:hid/entries/:id` | |
| PATCH | `/households/:hid/entries/:id` | Change a live spend's `amount` and/or `note`. Entries are immutable, so this reverses the spend and records a new one: **the id changes** (`replaced_entry_id` in the answer) |
| POST | `/households/:hid/entries/:id/reverse` | Undo any entry (writes a mirror entry). An undo can't be undone |

### Receipt scanning

The same flow as the app: upload, Dura reads it and suggests an envelope per
line, you check and confirm. Nothing is deducted until you confirm.

| Method | Path | |
|---|---|---|
| POST | `/households/:hid/receipt_scans` | multipart `image` (photo or PDF). `status` starts at `reading` |
| GET | `/households/:hid/receipt_scans?status=...` | Default: the ones waiting to be checked (`reading`, `ready`, `failed`) |
| GET | `/households/:hid/receipt_scans/:id` | Lines with suggested envelopes. Poll until `status` is `ready` (or `failed`: add the lines yourself) |
| POST | `/households/:hid/receipt_scans/:id/confirm` | Records one spend per envelope. Omit `lines` to accept the suggestions; or send `lines: [{ name, amount, envelope_id }]` (a line without `envelope_id` is skipped). `paid_from_envelope_id`: one envelope's cash paid for everything |
| DELETE | `/households/:hid/receipt_scans/:id` | Discard |

### Funding sources

| Method | Path | |
|---|---|---|
| GET | `/households/:hid/funding_sources?include_archived=true` | |
| POST | `/households/:hid/funding_sources` | `name` |
| PATCH | `/households/:hid/funding_sources/:id` | `name`; `archived: false` restores |
| DELETE | `/households/:hid/funding_sources/:id` | Archive |

## Objects

**Envelope**: `id, name, emoji, kind ("envelope" | "piggy"), color, position, group_id, archived,
balance(_cents)`; envelopes add `monthly_budget(_cents), spent_this_month(_cents),
needs(_cents), budget_state (null | "warn" | "over")`; the piggy adds `goal(_cents), goal_name`.

**Entry**: `id, kind, occurred_at, note, summary, created_by {id, first_name}, undone,
reversal_of_entry_id, has_receipt, postings [{account: "envelope" | "external",
envelope_id | external, amount(_cents)}]`, plus `spend {budget_envelope_id,
paid_from_envelope_id, borrowed, category, receipt_scan_id, amount(_cents)}` or
`cash_in {funding_source_id, funding_source_name, electronic, cash, exchange_cost}`.
`summary` is one plain-English line, ready for a chat message.

**Envelope group**: `id, name, position, envelope_ids, envelope_count, cash(_cents)`
(the active envelopes in it, in table order, and the cash they hold). The table
(`GET /households/:id`) includes `groups` too.

**IOU**: `debtor_envelope_id/name, creditor_envelope_id/name, amount(_cents), summary`.

**Receipt scan**: `id, status, merchant, purchased_on, total(_cents), lines_total(_cents),
lines [{name, amount(_cents), envelope_id, envelope_name}], allocation, entry_ids, error`.

## Rules for clients and agents

- Resolve envelopes by id. Names change; ids don't. Read `GET /households/:id`
  once and keep the map.
- Send an `Idempotency-Key` on every write you might retry.
- Show the `summary` and the new balances back to the person; don't recompute
  balances yourself.
- Never put a token in a URL, a chat message or a commit. Use one token per
  app or agent so each can be revoked alone.
