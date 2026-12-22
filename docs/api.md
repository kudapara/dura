# Dura API (v1)

A JSON API for apps, scripts and AI agents. It does what a member does in the
app: read the table, record spends, cash in, move cash, square up IOUs, count
cash, scan receipts, borrow from the piggy, keep a savings group's book
(mukando), and undo. Every write goes through the same ledger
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

1. **Account page** (Settings → your name at the top → Apps and agents →
   Create). The best way to hand a token to an agent: no password changes hands.
   Name it after what will use it ("Hermes assistant").
2. **Email and password**:

   ```
   POST /api/v1/tokens
   { "email_address": "you@example.com", "password": "...", "name": "My script" }
   → 201 { "data": { "id": 15, "name": "My script", "token": "dura_...", "created_at": "...", "user": {...} } }
   ```

The token is shown once. Dura stores only its SHA-256. Tokens don't expire;
revoke them from the Account page in Settings (they're listed under "Apps and agents")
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
  household's currency: `"balance_cents": 5050, "balance": "$50.50"`. The
  display string is what the app shows: always with cents, and a true minus
  sign (U+2212, not a hyphen) for a negative amount, as in `"−$15.00"`.
- Amounts you send are **currency units**: `"amount": "74.99"`, `74.99` and
  `"R74.99"` are all seventy-four and change. **`12` means twelve, not twelve
  cents.** To send cents, use the `_cents` field instead: `"amount_cents": 7499`
  (must be an integer).

### Currencies

A household has a **home currency** (`currency_code`, `currency_symbol`); most
households only ever use that one, and for them nothing below changes.

- Each **envelope holds one currency** (`currency_code`, default the home
  currency; `USD`, `ZWG` (ZiG), `ZAR`, `BWP`, `GBP`, `EUR`). It is fixed once
  the envelope has been used. The piggy holds the home currency.
- Every object that carries money carries its `currency_code`, and its display
  strings use that currency's symbol (`"ZiG300"`, `"R74.99"`). Amounts you send
  are in the currency of the envelope they touch.
- Money never moves between currencies except by an **exchange**
  (`POST .../exchanges`). A spend's budget and cash envelopes must share a
  currency, a move or a settle too: change the money first, then pay.
- Plain totals (`totals.cash_in_envelopes`, ...) are the **home currency's
  only**, never a sum across currencies. `totals_by_currency` has one row per
  currency, and `approximate_home_total` is a display-only `≈` figure at the
  household's last exchange rate for each currency, with the rates and the
  dates they were set (`null` with one currency; `amount_cents: null` and
  `missing_rates` when a currency has never been exchanged).
- Rates are never stored or fetched: an exchange's rate is the exact ratio of
  its two amounts.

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
| 403 | `keeper_only` | Mukando: only the group's keeper records, reverses, adds places and finalises |
| 403 | `consent_required` | The account hasn't agreed to Dura's terms yet (or the text changed). Open `/consent` in a browser, then retry. `/me` and `/tokens` still work. |
| 404 | `not_found`, `route_not_found` | Not in your household (or savings group), or no such endpoint |
| 409 | `idempotency_key_in_progress` | See above |
| 409 | `arrangement_stale` | Envelope or group order: the envelopes (or groups) changed since you read them |
| 422 | `ledger_error` | The ledger refused it ("Splits add up to $90.00 but you have $100.00 in cash.") |
| 422 | `mukando_error` | A savings group's rules refused it ("The pool can lend $60.00 (savings and repayments only).") |
| 422 | `invalid` | Validation failed (`details` per field) |
| 422 | `idempotency_key_reused`, `not_editable` | See above / the entry can't be edited |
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
| GET | `/households/:id` | **The table**: totals (incl. `lent_out`: what open loans still owe the piggy, not counted in `piggy`), every envelope (balance, budget, spent, needs), `envelope_totals_by_member` (see below), IOUs, receipts to check, streak, `loan_repayments_due` |
| GET | `/households/:hid/members` | People in the household (first name, role) |
| GET | `/households/:hid/month_summary?month=YYYY-MM` | Budget vs spent per envelope, exchange cost, saved |
| GET | `/households/:hid/recap?month=YYYY-MM` (or `?year=YYYY`) | The month or year in review: cash in, spent, saved, exchange cost, top envelopes, stamps earned, best streak, piggy progress |
| GET | `/households/:hid/ious` | Which envelope owes which |

### Envelopes

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/envelopes?include_archived=true&owner=me` | `owner`: `me`, a member's user id, or `everyone` (nobody keeps it) |
| GET | `/households/:hid/envelopes/:id` | Envelope + its 10 most recent entries |
| POST | `/households/:hid/envelopes` | `name`, `color` (one of the ten keys below; a `#RRGGBB` becomes the nearest), `monthly_budget`, `group_id`, `owner_id`, `currency_code` (default: the home currency); `emoji` is still accepted for older clients |
| PATCH | `/households/:hid/envelopes/:id` | same fields (`group_id: null` takes it out of its group, `owner_id: null` makes it everyone's); any envelope also `goal`, `goal_name`, `goal_due_on` (the piggy never takes a group or a keeper) |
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
How the table looks (grid, list or groups) is a per-person setting in the web
app and isn't part of the API.

**Envelope colour** is one of ten keys: `amber`, `clay`, `rose`, `plum`,
`blue`, `teal`, `green`, `olive`, `slate`, `ink`. The app shows it as a small
dot beside the name and in the progress bar. Envelopes come back with the key;
a hex colour you send is mapped to the nearest key. `emoji` is still stored
and returned for older clients, but the app no longer shows it: don't rely on
it to tell envelopes apart.

**Whose envelope.** `owner_id` is the member who keeps an envelope (a user id
from `/members`, or `"me"`); `null` is everyone's, the default. It is a label
and a filter only: every member still sees every envelope and may spend from
it, and it doesn't change pockets or allowances. A user id from another
household is `404`. The table's `envelope_totals_by_member` is one row per
member (`user_id, first_name, cash(_cents), monthly_budget(_cents),
spent_this_month(_cents)` over the envelopes they keep), then an `everyone:
true` row for the envelopes nobody keeps.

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
| POST | `/households/:hid/spends` | `envelope_id` (budget it counts against), `amount`, `note`, `paid_from_envelope_id` (whose cash paid; a different envelope creates an IOU), `category`, `occurred_at`, `receipt` (one file) and/or `receipts[]` (several; multipart). See [Receipt files](#receipt-files) |
| POST | `/households/:hid/cash_ins` | `cash`, `electronic` (what left the bank; defaults to `cash`; the difference is exchange cost), `funding_source_id` (defaults to the first), `splits` (all in one currency), `repayments` (see Loans), `note`, `occurred_at`, `electronic_currency_code` (when the money arrived in another currency than the cash: then send both `electronic` and `cash`) |
| POST | `/households/:hid/moves` | `from_envelope_id`, `to_envelope_id`, `amount`, `note`, `occurred_at`, `attributed_to_member_id` (optional: whose money it is, for goal contributions; a member id from `/members`, default you). Feed the piggy by moving to it |
| POST | `/households/:hid/exchanges` | `from_envelope_id`, `to_envelope_id` (another currency), `from_amount` (what was handed over), `to_amount` (what came back) **or** `rate` (a rate the person gave: `"30"` = 30 of the to-currency per 1 of the from-currency; `to_amount` is then rounded half up), `fee` (kept by the changer, on top of `from_amount`), `note`, `occurred_at`. Undo with `POST .../entries/:id/reverse` |
| POST | `/households/:hid/settlements` | `debtor_envelope_id`, `creditor_envelope_id`, `amount` (omit to settle the whole IOU), `note` |
| POST | `/households/:hid/cash_counts` | `envelope_id`, `counted`, `reason` (needed if it doesn't match: `forgot_spend`, `change_not_recorded`, `lost`, `found_extra`, `other`) |
| POST | `/households/:hid/allowances` | `member_id` (who gets it; must be in the household), `amount`, `envelope_id` (budget it counts against), `paid_from_envelope_id` (whose cash; defaults to `envelope_id`), `note`, `occurred_at` |

`splits` is a list, `[{ "envelope_id": 1, "amount": "60" }, { "envelope_id": 6, "amount_cents": 4000 }]`,
or an object keyed by envelope id, `{ "1": "60", "6": "40" }`. Splits plus repayments must add up to `cash`.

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

### Loans from the piggy

A member borrows from the shared piggy bank (`kind: "personal"`: the cash goes
to their private pocket and they repay it from there), or the household does
(`kind: "joint"`: the cash goes into `destination_envelope_id` and any member
repays it from household envelopes). Every loan starts as a request: nothing
moves until **another** current member approves, and the piggy's cash is
checked again at approval. In a one-member household the request is approved
and paid out at once. All of these are `404` from a private pocket or the
sample household. Every write takes an `Idempotency-Key`.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/loans` | `?status=pending\|open\|behind\|closed\|declined\|cancelled`. Newest first; `meta.count` |
| GET | `/households/:hid/loans/:id` | The loan plus `schedule` and `history` |
| POST | `/households/:hid/loans` | `kind`, `amount` (> 0, at most the piggy's cash), `months` (1-60), `purpose` (up to 60 characters), `rate` (flat percent over the whole loan, 0-100, default 0; or `rate_bps`), `start_on` (first payment month; default and earliest: the first month start after today), `destination_envelope_id` (joint). `201` with the loan, `pending` (or `open` when you're the only member) |
| POST | `/households/:hid/loans/:id/approve` | `note`. Another member; pays it out |
| POST | `/households/:hid/loans/:id/decline` | `note`. Another member; nothing moves |
| POST | `/households/:hid/loans/:id/cancel` | The requester, while it's pending |
| POST | `/households/:hid/loans/:id/repay` | `amount` (omit: what's due now; at most what's left), `from_envelope_id`, `note`, `occurred_at`. Joint: any member, a household envelope (required). Personal: only the borrower, a pocket envelope (default the pocket's first). `201` like any write, plus `loan` |
| POST | `/households/:hid/loans/:id/skip` | Moves the next unpaid instalment and the rest a month on |
| POST | `/households/:hid/loans/:id/reschedule` | `months`, `start_on`. Spreads what's left over a new plan |
| POST | `/households/:hid/loans/:id/forgive` | `amount`, `note`. Anyone but the borrower (joint: anyone but the requester); forgiving the rest closes it |

Loan actions other than `repay` answer `200` with the loan (with `schedule`
and `history`). Refusals are `422 ledger_error` with a message for people
("The piggy has $500.00 in cash. You can borrow up to $500.00.").

- **Fixed total.** `total = amount + round(amount × rate%)`, fixed when asked.
  Instalments are `floor(total ÷ months)`; the last takes the remainder. Paying
  early pays the agreed total; skip and reschedule never change it, and there
  are no penalties. A repayment pays the oldest unpaid instalment first;
  `behind` means a past-due instalment is unpaid.
- **Disclosure.** Every loan carries `money_lent`, `amount_paid_to_borrower`
  and `interest_rate_flat` (show them together), plus `annual_equivalent`
  (the APR of the plan: the monthly rate that discounts the instalments back
  to the amount paid out, × 12, rounded to a whole percent) and `high_annual_rate` (a personal loan whose APR, before rounding, is over 5% a
  year: warn, don't block; always false for a joint loan). Dura never suggests a rate and charges nothing.
- **Cash-in repayments.** The table's `loan_repayments_due`
  (`[{loan_id, label, household_id, due(_cents)}]`) lists what a cash-in into
  that book can repay now: a shared household's joint loans, or in your
  private pocket your own personal loans. Send them as `repayments` on
  `POST .../cash_ins`, a list `[{ "loan_id": 7, "amount": "100" }]` or an
  object `{ "7": "100" }`; the cash-in and the repayments are recorded
  together or not at all. The answer adds `repayments [{loan_id, label,
  amount(_cents), remaining(_cents), status}]`.
- **Undo.** `POST /households/:hid/entries/:id/reverse` on a repayment's
  `entry_id` (in `history`) reopens it. Undoing the payout is allowed only
  while nothing has been repaid or forgiven, and cancels the loan.
- **Privacy.** Everyone in the household sees every loan, its plan and its
  repayments. Nothing from the borrower's private pocket (balance, envelopes,
  entries) is ever in a loan or a household answer.

### Paying off debt

Debts the household owes **outside** Dura (a credit card, a store account, a
bank loan, family or a friend) and a plan for paying everything off. A debt is
a record of what was agreed, never a bank balance: logging a payment lowers the
recorded balance and nothing else, unless you send `record_spend_from`, which
also records an ordinary spend from that envelope. Every write takes an
`Idempotency-Key`.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/debts` | `?status=active` (default), `paid_off`, `archived` or `all`; `meta.count` |
| POST | `/households/:hid/debts` | `name` (1-60), `balance` (what's owed now, 0 or more), `rate` (percent a year, 0-1000, default 0; or `rate_bps`), `minimum_payment` (a month, default 0), `kind` (`credit_card`, `store_account`, `bank_loan`, `family`, `other` default), `lender`, `due_day` (1-31), `note`. `201` with the debt |
| GET | `/households/:hid/debts/:id` | The debt plus `history` |
| PATCH | `/households/:hid/debts/:id` | Any detail above except `balance` (that is `correct`, so the history keeps it) |
| DELETE | `/households/:hid/debts/:id` | Archive: it leaves the plan; history stays |
| POST | `/households/:hid/debts/:id/pay` | `amount` (up to what's owed), `note`, `record_spend_from` (an envelope id: also records a spend). `200` with the debt; with `record_spend_from`, `201` like any write plus `debt`. Paying it all marks it `paid_off` |
| POST | `/households/:hid/debts/:id/correct` | `balance`, `note`. A new figure from a statement; `0` marks it paid off |
| POST | `/households/:hid/debts/:id/paid_off` | Balance to 0 (kept in the history) and `paid_off` |
| POST | `/households/:hid/debts/:id/reopen` | Back in the plan with its last balance |
| GET | `/households/:hid/debt_plan` | The plan with the household's saved `strategy` and `extra`; pass `?strategy=` and `?extra=` for a what-if (nothing is saved) |
| PATCH | `/households/:hid/debt_plan` | `strategy` (`highest_interest` or `smallest_balance`), `extra` (a month, on top of the minimums). Saved for the household |

- **The plan** lists outside debts plus the Dura loans the household owes
  (open joint loans) and the token's person owes (their own open personal
  loans; another member's personal loan is theirs). Mukando loans are not
  included. Each month: interest on outside debts (APR ÷ 12 on the balance,
  rounded half up to the cent), then every minimum (a Dura loan pays its next
  agreed instalment), then the rest of the monthly budget (the minimums plus
  `extra`) to the first debt in order. A paid-off debt's payment rolls into the
  next one. Month 1 is next month.
- **Order.** `highest_interest`: highest APR first; a Dura loan counts as 0%
  because its flat interest was fixed when agreed, so paying it early saves no
  interest (only time). `smallest_balance`: smallest balance first.
- **Answers.** `months`, `debt_free_on` (first of the month), `interest`,
  `monthly_budget`, `minimums_only {months, interest}`, `months_sooner`,
  `interest_saved`, and `debts [{source ("external" | "dura_loan"), id, name,
  position, balance, monthly_payment, annual_rate_bps, flat_interest,
  payoff_month, payoff_on, interest, never_pays_off, monthly_interest}]`.
  `never_pays_off` means the minimum doesn't cover the first month's interest:
  that debt has no position and is left out of the date. Nothing is simulated
  past `max_months` (600); `capped: true` and a null date say so.
- These are estimates from the figures entered. Say so, and never present
  them as balances. Nothing in the plan moves money.

### Investments

Things the household pays into over time and keeps: a stand, a car, shares.
An investment is a record, never an envelope, so its money is in no cash
total. Only `pay` moves money: one entry of kind `investment` takes
`amount` plus every charge out of the paying envelope. `amount` goes toward
the investment; the charges (bank charge, platform fee, tax) are kept apart.
Totals are worked out from the payments that have not been undone, so
`POST /entries/:id/reverse` is how a payment is corrected. Every write takes
an `Idempotency-Key`.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/investments` | `?status=active` (default), `archived` or `all`; `meta.count` |
| POST | `/households/:hid/investments` | `name` (1-60). Optional: `payee`, `price` (the full price before fees and taxes; leave out for something open-ended like shares), `monthly_payment`, `target_on` (finish by), `paid_before` (paid before it was added here; counts toward the price, moves nothing), `envelope_id` (where payments usually come from), `currency_code` (defaults to that envelope's, else the household's), `note`. `201` with the investment |
| GET | `/households/:hid/investments/:id` | The investment plus `charges_by_type`, `charges_by_category`, `by_member` and `payments` |
| PATCH | `/households/:hid/investments/:id` | Any detail above. `envelope_id: null` clears it |
| DELETE | `/households/:hid/investments/:id` | Archive: it leaves the list; its payments stay |
| POST | `/households/:hid/investments/:id/reopen` | Back on the list |
| POST | `/households/:hid/investments/:id/pay` | `envelope_id` (required), `amount` (toward it; may be left out), `charges` (a list of `{charge_type_id` or `name`, `amount}`; a new `name` joins the household's list, with `category` if given), `note`, `occurred_at`. `amount` and `charges` can't both be empty. `201` like any write (`entry`, `envelopes`) plus `investment` |
| GET | `/households/:hid/charge_types` | The household's cost types; `?all=1` includes archived ones |
| POST | `/households/:hid/charge_types` | `name` (1-40, unique whatever the capitals), `category` (`fee` default, `tax`, `interest`, `other`) |
| PATCH | `/households/:hid/charge_types/:id` | `name`, `category`, `archived: false` to bring it back |
| DELETE | `/households/:hid/charge_types/:id` | Archive: no longer offered; payments that used it keep it |

- **The figures.** `paid` is what has gone toward it (`paid_before` plus
  payments). `charges` is the extra costs. `paid_out` is both: everything that
  has left the household for it. With a price (`priced: true`): `remaining`,
  `percent`, `paid_up`, and `full_cost`, the price plus the costs so far (what
  it will have cost in all, at least). Without one, `price`, `remaining` and
  `percent` are null.
- **The plan.** With `monthly_payment`: `this_month` (toward it this month),
  `payments_to_go` and `projected_on` (the month the price is met at that
  rate). With `target_on`: `monthly_needed`, and `on_track` when both are set.
- **Currency.** The paying envelope must hold the investment's currency;
  otherwise `422`: exchange first.
- A payment is not a spend: it counts against no envelope's budget. Like a
  spend, it may take the envelope below zero.

### What we buy

What the household buys, item by item. A **product** is one thing the
household buys ("Bread", "Cooking oil"), whatever the brand or size on the
slip. A **purchase line** is one bought line on a spend: it comes from a
confirmed receipt scan, a finished shopping list or a list of items put on
a spend. Lines are records about a spend, never money, and count only while
that spend has not been undone. Every figure is worked out from the
household's own lines; nothing is looked up or predicted by a model.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/products` | `?period=month`, `quarter` (default), `year` or `all`; `?sort=spend` (default), `often` or `name`. `meta.count`, `meta.itemised` |
| GET | `/households/:hid/products/due` | What is due before the month ends: `by`, `items` (each a product with `estimate`), `total`, and `bill_suggestions` |
| GET | `/households/:hid/products/cuts` | `itemised`, `nice_to_haves`, `cheaper_shops`, `bigger_packs`, `price_rises`. Each saving carries `saving_monthly` |
| GET | `/households/:hid/products/:id` | The product plus `price_change`, `basis_size`, `shops` and its last 100 `purchases` |
| PATCH | `/households/:hid/products/:id` | `necessity` (`need`, `nice`, or `null` to let Dura guess again), `name`, `aisle` |
| POST | `/households/:hid/products/:id/merge` | `into_id`. Every purchase moves to that product and later lines with the merged name follow. `422 cannot_merge` |
| GET | `/households/:hid/entries/:id/items` | The purchase lines on a spend |
| PUT | `/households/:hid/entries/:id/items` | `items` (a list of `{name, amount}`; `amount` may be left out) or `text` (`"tomatoes 2.50\nonions"`). Replaces what was listed by hand; an empty list clears it. `422 cannot_itemise` |

- **A product.** `times` and `spent` are for the period asked for. `usual` is
  the middle price of one purchase, `monthly` the spend per 30 days over the
  last 90, `gap_days` the middle gap between purchases (null until it has
  been bought three times) and `due_on` the last purchase plus that gap.
  `rhythm` is `staple` (every two weeks or less), `regular`, `occasional` or
  `one_off`.
- **Need or nice-to-have.** `necessity` is `need`, `nice` or null.
  `necessity_suggested: true` means it is Dura's suggestion (from AI when
  the household has it on, otherwise from the name); a
  member's choice is never overwritten.
- **Estimated amounts.** A line from a finished list or a typed list has no
  printed price: its `amount` is a share of the spend and `estimated` is
  true. Estimated lines count toward `times` and `spent`, never toward
  `usual`, `price_change`, `shops` or any saving.
- **Itemised share.** `itemised.share` is the part of the period's spend
  that has purchase lines (0 to 1). Savings rest on that part only; say so
  when you report them.
- **Listing a spend's items.** Amounts given are kept; what is left of the
  spend is shared between the items without one. The total may not exceed
  the spend. A spend recorded from a receipt or a finished list already has
  its lines and refuses.
- **Bill suggestions** are things bought at least three times, a week or a
  month apart, for about the same amount. Add one with `POST /bills`.

### Bills

What the household has committed to pay (rent, school fees, DStv, a lay-by)
with an amount and a due date. A bill is a **plan**: nothing moves and no
envelope balance changes until you pay a due date, and paying records an
ordinary spend from the bill's envelope. Part payments are fine; undoing the
spend reopens the due date. Every write takes an `Idempotency-Key`.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/bills?member=me` | This month's `totals`, each member's figures (`members`) and the due dates grouped `overdue`, `due_soon`, `later`, `paid`, `skipped`. `member` (`me` or a user id) narrows it to one person (see below) |
| POST | `/households/:hid/bills` | `name` (1-60), `amount`, `envelope_id` (which envelope pays it), `due_on` (`YYYY-MM-DD`), `repeat` (`none` default, `weekly`, `monthly`, `yearly`), `note`, and who pays it: `split`, `member_ids`, `shares` (see below) |
| GET | `/households/:hid/bills/:id` | The bill and its due dates |
| PATCH | `/households/:hid/bills/:id` | Any of the above, "all future": future unpaid due dates follow. A new `due_on` or `repeat` regenerates them from the new anchor (paid ones stay as history) |
| DELETE | `/households/:hid/bills/:id` | Archive. Past due dates and their payments stay |
| GET | `/households/:hid/bills/:bid/occurrences` | Every due date of the bill |
| PATCH | `/households/:hid/bills/:bid/occurrences/:id` | `amount`. This due date only, never below what is already paid |
| POST | `/households/:hid/bills/:bid/occurrences/:id/pay` | `amount` (default: what's left), `note`. Answers like any write, plus `occurrence` |
| POST | `/households/:hid/bills/:bid/occurrences/:id/match` | `entry_id` (an existing spend from the bill's envelope), `amount` (default: as much as both can take). Links it; nothing moves |
| POST | `/households/:hid/bills/:bid/occurrences/:id/skip` | Not this time. Refused if anything is paid |
| DELETE | `/households/:hid/bills/:bid/occurrences/:id/skip` | Unskip |

A due date's `state` is `unpaid`, `part_paid`, `paid` or `skipped`, derived
from its live payments; `paid` and `remaining` are computed from them. The
month's `totals` are `committed`, `paid`, `still_due` and `carried_over`
(unpaid from before this month). Months follow the household's
`month_start_day`; monthly and yearly due dates keep the day you picked (the
31st becomes the 28th in February and the 31st again in March).

### Shopping lists

A household's shared lists ("Groceries", "Month-end bulk shop"), each linked
to the envelope the shop is paid from (the groceries envelope by default). A
list is a **plan**: adding, claiming and ticking never move money. `finish`
records one ordinary spend for the ticked items, through the same path as
`POST /spends`, and takes them off the list; unticked items stay. Every change
shows up live on the other members' open lists. Every write takes an
`Idempotency-Key`.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/grocery_lists` | The active lists with their `summary` (`?include_archived=true` adds archived ones) |
| POST | `/households/:hid/grocery_lists` | `name` (1-60), `envelope_id` (default: the groceries envelope; `null` for none yet) |
| GET | `/households/:hid/grocery_lists/:id` | The list, its `summary` and its open `items` |
| PATCH | `/households/:hid/grocery_lists/:id` | `name`, `envelope_id` |
| DELETE | `/households/:hid/grocery_lists/:id` | Archive. Bought items keep their spends |
| POST | `/households/:hid/grocery_lists/:id/finish` | `amount` (what you paid; default: the ticked estimates, only when every ticked item has one), `envelope_id` (counts against; default: the list's), `paid_from_envelope_id` (whose cash; an IOU when it differs), `note` (default: the item names), `occurred_at`. Answers like any write, plus `list` |
| POST | `/households/:hid/grocery_lists/:id/clear` | The ticked items off the list with **no** spend (the shop is already recorded, say by a receipt). `meta.cleared` is the count |
| GET | `/households/:hid/grocery_lists/:lid/items` | Open items (`?include_done=true` adds bought ones with their `entry_id`) |
| POST | `/households/:hid/grocery_lists/:lid/items` | `name` (1-80), `quantity` (free text, "2 kg"), `aisle`, `estimate` |
| PATCH | `/households/:hid/grocery_lists/:lid/items/:id` | Any of `name`, `quantity`, `aisle`, `estimate` (`null` clears it) |
| DELETE | `/households/:hid/grocery_lists/:lid/items/:id` | Remove an item that isn't bought yet |
| POST | `/households/:hid/grocery_lists/:lid/items/:id/claim` | "I'll get this". Refused while someone else has it |
| DELETE | `/households/:hid/grocery_lists/:lid/items/:id/claim` | Unclaim. Only the person who claimed it |
| POST | `/households/:hid/grocery_lists/:lid/items/:id/tick` | Into the trolley, with who and when. `DELETE` on the same path unticks |

`aisle` is `produce`, `dairy`, `meat`, `pantry`, `household`, `care` or
`other`. Leave it out and it is suggested from the name by a small keyword
map (no AI). Leave `estimate` out and it is filled from the household's own
confirmed receipt scans when a similar line is found (`estimate_source:
"history"`; typed ones are `"member"`). Estimates are never a quote: show them
as estimates. When a receipt scan is confirmed, open items its lines clearly
name are ticked (`ticked_from_receipt_scan_id`); nothing is finished for you.
**Who pays a bill.** `split` is `everyone` (the default, and what every
older bill is: every member, equal shares), `equal` with `member_ids` (those
members, equal shares; one id makes it theirs alone; `"me"` is you) or
`custom` with `shares: [{user_id, amount | amount_cents}]`, which must add up
to the amount (`422` otherwise, and nothing is written). Leave `split` out
of a PATCH to keep who pays it; changing a custom bill's `amount` needs new
`shares` too. Shares are whole cents: an equal split gives the odd cent to
the member with the lowest user id (10.01 between two is 5.01 and 5.00), and
a due date changed on its own is split in the bill's proportions the same
way. A user id from another household is `404`. Someone who leaves the
household stops being anyone's share (a custom bill becomes equal between who
is left; a bill with nobody left is everyone's again).

A bill adds `split` and `responsible [{user_id, first_name, share(_cents)}]`.
A due date adds `shares [{user_id, first_name, share(_cents), still_due(_cents)}]`,
and each payment `paid_by {id, first_name}`: whoever recorded the spend.

**Per person.** `members` on `GET .../bills` is each member's month:
`committed` (their shares), `paid` (live payments **they** recorded, on anyone's
bill) and `still_due` (their part of what is left). A payment by A on B's bill
pays the bill and counts as paid by A; B owes nothing more and no IOU is made
(envelope IOUs stay the only IOUs). Everyone's `committed` and `still_due` add
up to the household's; `paid_by_others(_cents)` is what people who have left
paid. With `?member=`, `member_id` is set, `totals` are that member's, the
due dates are the ones they are responsible for or paid towards, and `bills`
the ones they are responsible for.

### Expected income and the month plan

Money the household knows is coming (a salary, a client payment), with a
funding source, an amount and expected dates. Like bills it is a **plan**:
nothing moves until the cash-in is recorded. Recording a cash-in marks an
expected date received when exactly one date fits (same funding source,
within 14 days); otherwise link one by hand. Every write takes an
`Idempotency-Key`.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/expected_incomes` | Active incomes and the open pay dates near today |
| POST | `/households/:hid/expected_incomes` | `name` (1-60), `amount`, `funding_source_id`, `expected_on` (`YYYY-MM-DD`), `repeat` (`none` default, `weekly`, `monthly`, `yearly`), `note` |
| GET | `/households/:hid/expected_incomes/:id` | The income and its pay dates |
| PATCH | `/households/:hid/expected_incomes/:id` | Any of the above |
| DELETE | `/households/:hid/expected_incomes/:id` | Archive. Received dates keep pointing at their cash-ins |
| GET | `/households/:hid/expected_incomes/:iid/occurrences` | Every pay date of the income |
| POST | `/households/:hid/expected_incomes/:iid/occurrences/:id/receive` | `entry_id`: the cash-in that arrived. Nothing moves |
| DELETE | `/households/:hid/expected_incomes/:iid/occurrences/:id/receive` | Unlink it |
| GET | `/households/:hid/plan` | The month's `expected_income`, `bills`, `left_after_commitments` and `warnings` (`?month=YYYY-MM`) |
| GET | `/households/:hid/payday_plan` | `?cash=120.50`: the suggested split (`lines`: envelope, amount, `reason` `bill`/`budget`/`piggy`) |

`left_after_commitments` is expected income minus bills still due: a plan,
not a balance (`plan_not_balance: true`). Warning `code`s are stable:
`over_committed` and `bill_before_income`. A pay date is `received` only while
its cash-in is live, so undoing the cash-in reopens it. The payday split is
plain Ruby arithmetic, the same for every surface; the coach may explain it,
never compute it.

### Bill reminders and the calendar feed

A nudge before a bill is due, by email and (for the installed app) web push:
"how early" days before, the day before, and on the day while it is unpaid.
These are **your** settings, not the household's: one switch covers every
household you belong to, and the time of day is read in each household's own
time zone. Every email carries a one-click unsubscribe link. Which bills is
per household (`scope`): `mine` (the default) nudges you for the bills you are
responsible for, and everyone's; `all` for every bill in that household.

| Method | Path | Body |
|---|---|---|
| GET | `/reminder_settings` | `enabled`, `days_before`, `at` (`HH:MM`), `show_amounts`, `push_devices`, `scopes [{household_id, scope}]` |
| PATCH | `/reminder_settings` | `enabled`, `days_before` (1-14), `at`, `show_amounts`; `scope` (`mine` / `all`) with `household_id` |
| POST | `/reminder_settings/test` | `household_id` (optional). Sends one email and one push now, nothing is claimed |
| POST | `/push_subscriptions` | `endpoint`, `keys: { p256dh, auth }` from the browser's `PushSubscription` |
| DELETE | `/push_subscriptions` | `endpoint`. Forgets that device (a sign-out does the same for that device) |

### Notifications

What Dura has told you, across every household and savings group you belong
to: something another member did, something waiting for your answer, or a
date that came round. You are never told about your own actions. Reading the
list changes nothing. Each line's words are written when you ask, from the
live records, so an undone spend drops out by itself.

| Method | Path | Body |
|---|---|---|
| GET | `/notifications` | `?unread=1` for new lines only. Each: `id`, `kind`, `category`, `text`, `detail`, `place`, `household_id`, `needs_you`, `unread`, `at`, `url`. `meta`: `needs_you` (how many wait on you), `unread` |
| POST | `/notifications/read` | `ids` (optional). Marks those lines read, or every line |
| GET | `/notification_settings` | `categories [{key, label, push, ...}]`, `quiet_hours {enabled, from, to}`, `show_amounts`, `push_devices`, `households [{household_id, name, level, muted_until}]`, `groups [{group_id, name, level}]` |
| PATCH | `/notification_settings` | `category` with `push`; for `needs_you` also `email`; for `money` also `spends_over` (an amount, `0` for every spend); for `shopping` also `all_lists`. `quiet_hours`, `quiet_from`, `quiet_to` (`HH:MM`), `show_amounts`. `level` (`all` / `needs_me` / `none`) with `household_id` or `group_id` |

Categories are `needs_you`, `money`, `dates`, `shopping` and `coach`. A
switch decides what reaches your phone; every line still lands in the list.
Account and security notices (a new sign-in, a new API token, a changed
password, who joins or leaves a household) have no switch and are also sent
by email. Creating a token with `POST /tokens` sends one.

The calendar feed is a private, revocable `.ics` URL per membership, for
Google Calendar, Apple Calendar or anything that reads iCalendar: bill due
dates as all-day events. The URL is a credential, so anyone who has it can
read the household's bills; it is only ever returned to the member. The URL is
`/calendar/feed.ics?token=...` (the token is a query parameter, so it never
lands in the request path a log keeps). Titles carry the bill name, and
amounts are only in it when you turn them on; the same is true of a push
body, which by default carries only the bill name and when it is due.

| Method | Path | Body |
|---|---|---|
| GET | `/households/:hid/calendar_feed` | `active`, `show_amounts`, `scope`, `url` |
| PATCH | `/households/:hid/calendar_feed` | `show_amounts` (`true` / `false`), `scope` (`all`, the default, or `mine`: only the bills you pay, and everyone's) |
| POST | `/households/:hid/calendar_feed/rotate` | A new URL; the old one stops working |
| POST | `/households/:hid/calendar_feed/revoke` | Stop the feed. Every old URL is dead |

### Activity

| Method | Path | |
|---|---|---|
| GET | `/households/:hid/entries` | Newest first. Filters: `envelope_id`, `kind` (`cash_in`, `spend`, `move`, `settle`, `adjustment`, `loan`, `write_off`), `member_id`, `month=YYYY-MM`, `since`, `until`, `include_undone=true`. Pages: `page`, `per_page` (max 100); `meta.next_page` is null on the last page |
| GET | `/households/:hid/entries/:id` | |
| PATCH | `/households/:hid/entries/:id` | Change a live spend's `amount` and/or `note`. Entries are immutable, so this reverses the spend and records a new one: **the id changes** (`replaced_entry_id` in the answer). A `move`, `settle` or `write_off` takes `note` only (an empty note clears it) and keeps its id: the note changes in place, the postings and balances do not, and the old note is kept with who changed it |
| POST | `/households/:hid/entries/:id/reverse` | Undo any entry (writes a mirror entry). An undo can't be undone |

### Receipt scanning

The same flow as the app: upload, Dura reads it and suggests an envelope per
line, you check and confirm. Nothing is deducted until you confirm.

| Method | Path | |
|---|---|---|
| POST | `/households/:hid/receipt_scans` | multipart `image` (one file) and/or `images[]` (several). `mode`: `pages` (default: the files are pages of one receipt, read together, one scan) or `separate` (one scan per file; `data` is then a list). `status` starts at `reading` |
| GET | `/households/:hid/receipt_scans?status=...` | Default: the ones waiting to be checked (`reading`, `ready`, `failed`) |
| GET | `/households/:hid/receipt_scans/:id` | Lines with suggested envelopes. Poll until `status` is `ready` (or `failed`: add the lines yourself) |
| POST | `/households/:hid/receipt_scans/:id/confirm` | Records one spend per envelope. Omit `lines` to accept the suggestions; or send `lines: [{ name, amount, envelope_id }]` (a line without `envelope_id` is skipped). `paid_from_envelope_id`: one envelope's cash paid for everything |
| DELETE | `/households/:hid/receipt_scans/:id` | Discard |

#### Receipt files

- Types: JPEG, PNG, WebP, HEIC/HEIF and PDF. The type is read from the file's
  bytes; the `Content-Type` and file name you send are ignored. Anything else
  is refused with `422 invalid_file`.
- Up to 15 MB a file, and up to 8 files for one receipt (a long slip in
  parts, front and back) or on one spend.
- A server that can't open HEIC refuses it with a message (`422 invalid_file`);
  send a JPEG instead.
- The daily cap (40 scans per household per day, `429 daily_limit`) counts
  scans: a receipt in several pages counts once; `mode=separate` counts each.

### Funding sources

| Method | Path | |
|---|---|---|
| GET | `/households/:hid/funding_sources?include_archived=true` | |
| POST | `/households/:hid/funding_sources` | `name`, `currency_code` (default: the home currency; "FNB Rand" is `ZAR`) |
| PATCH | `/households/:hid/funding_sources/:id` | `name`; `archived: false` restores |
| DELETE | `/households/:hid/funding_sources/:id` | Archive |

### Mukando (savings groups)

A savings group (mukando) keeps its **own book**: it never touches a
household, an envelope or a pocket, so these paths live under `/mukando`, not
`/households`, and someone who is only in a group can use them. A group is
visible only through your own active membership; anything else is a `404`.
Members are first names and member ids (`member_id`), never emails. Amounts
are in the **group's** currency. Months are counted from 1. Every answer
carries `meta.records_only`, Dura's words that it keeps the group's records
and never holds or moves the money. Every write takes an `Idempotency-Key`.

The **keeper** records; each member an entry involves **confirms** it (the
contributor, the recipient, the borrower, both holders of a handover). An
entry is `pending` until they all do, `disputed` if one disputes, and only
`confirmed` entries count in balances; waiting money is always reported
apart. Nothing is edited in place: the keeper reverses an entry and records
it again. Refusals are `422 mukando_error` with a message for people; a
keeper-only action by someone else is `403 keeper_only`.

**People only.** Confirming, disputing, answering a swap, answering a keeper
offer, recording a write-off and finalising a share-out are a person's own
decisions. An agent never makes them on its own initiative.

Starting a group, inviting, joining (each member ticks the group agreement
herself), starting a cycle (the keeper ticks the loan-charge notice),
leaving and the CSV export of your records are on the web only.

| Method | Path | |
|---|---|---|
| GET | `/mukando/groups` | Your groups: rules of the running cycle (`cycle.rules` in plain words), `pool {total, waiting, disputed}`, `you {member_id, keeper}`; `meta.waiting_for_you` |
| GET | `/mukando/groups/:gid` | The group home: `members`, `this_month`, `position`, `locations`, `loans`, `lendable`, `waiting_for_you`, `keeper_offer`, and for the keeper `disputed` |
| GET | `/mukando/groups/:gid/position` | Your position: paid in (confirmed, waiting, disputed), owed, `owed_cleared_by_confirming`, your payout month, loans, `share_out_if_ended_today` with its breakdown |
| GET | `/mukando/groups/:gid/rotation` | Every month: recipient, pot, paid out, each member's state (`paid`, `waiting`, `disputed`, `part`, `missing`, `not_due`); `swaps_waiting` |
| GET | `/mukando/groups/:gid/entries` | The book, newest first. Filters: `status`, `kind`, `cycle`. Pages: `page`, `per_page` (max 100); `meta.total` |
| GET | `/mukando/groups/:gid/entries/:id` | One entry with its `note` and `confirmations`. The entry `note` shows to the keeper, the member who recorded it and the members asked to confirm it (`null` for everyone else); a dispute note shows to the keeper and to whoever wrote it |
| POST | `/mukando/groups/:gid/entries` | Keeper. `kind` and its fields (below), `occurred_on` (`YYYY-MM-DD`, default today), `note`. `201` with `entry`, the `locations` it moved and the `pool` |
| POST | `/mukando/groups/:gid/entries/:id/reverse` | Keeper. `note`. The entry stops counting; record the right one again |
| GET | `/mukando/groups/:gid/locations` | Where the money is: each place's confirmed `balance`, `waiting_change`, `disputed_change`; `meta.pool_total` (they add up to it). `?include_archived=true` |
| POST | `/mukando/groups/:gid/locations` | Keeper. `holder_member_id`, `kind` (`cash` or `account`), `label` (a name like "Rudo — EcoCash"; full account, card or phone numbers and email addresses are refused; "…1234" is fine) |
| POST | `/mukando/groups/:gid/locations/:id/archive` | Keeper. Puts away an empty place (past entries still name it) |
| GET | `/mukando/groups/:gid/loans` | Pool loans. `?state=pending\|open\|repaid\|void` |
| GET | `/mukando/groups/:gid/loans/:id` | The loan plus its `entries` |
| GET | `/mukando/confirmations` | Across your groups: `waiting_for_you` (each with `id`, the `entry` and, for a loan, the `loan`) and, in groups you keep, `disputed_in_groups_you_keep` |
| POST | `/mukando/confirmations/:id/confirm` | People only. Your own word that the money moved |
| POST | `/mukando/confirmations/:id/dispute` | People only. `note` (required): what's wrong. The keeper sees it |
| POST | `/mukando/groups/:gid/swaps` | `with_member_id`. Asks to swap payout months; nothing changes until she agrees |
| POST | `/mukando/groups/:gid/swaps/:id/accept` | People only. The member asked (`/decline` too); the asker can `/cancel` |
| POST | `/mukando/groups/:gid/keeper` | Keeper. `member_id`: offers her the book; you stay keeper until she accepts |
| POST | `/mukando/groups/:gid/keeper/accept` | People only. The member offered; `/decline` says no (or, from the keeper, withdraws the offer) |
| GET | `/mukando/groups/:gid/share_out` | Every member's line and how it is made up: "if the cycle ended today" while it runs (`ready` from the last day), the final lines and `payments` once closed |
| POST | `/mukando/groups/:gid/share_out/finalise` | Keeper, people only. From the cycle's last day, when nothing is waiting and nobody still owes: the cycle closes and each member confirms what she received |

Entry kinds for `POST /mukando/groups/:gid/entries`:

| `kind` | Fields |
|---|---|
| `contribution` | `member_id`, `month`, `location_id` (where the money is now), `round_amount`, `savings_amount` (omit both: whatever is still unrecorded for that member and month) |
| `payout` | `month`, `location_id` (paid from), `amount` (omit: the month's confirmed pot not yet paid out) |
| `loan` | `member_id`, `amount`, `location_id`. `dry_run: true` answers `200 {dry_run, loan}` with the loan's figures and nothing saved: show it to the person first |
| `repayment` | `loan_id`, `amount` (omit: everything left), `location_id` (where it went) |
| `handover` | `amount`, `from_location_id`, `to_location_id` (both holders confirm) |
| `share_out` | `member_id`, `location_id`, `amount`: re-recording a reversed share-out line after the cycle closed |
| `write_off` | `member_id`, `note`: at share-out, what she still owes, let go by the group. The members who bear it confirm it (people only): round money she owes a member comes off that member's line; a loan the pool can't get back comes off the other positive lines in proportion |

- **Rules.** A cycle has one month per member; each member pays `round` to
  that month's recipient and `savings` into the pool on the contribution
  day. A missed payment shows as owed. There are no fines. The rules are
  frozen for the cycle (`cycle.rules` says them in plain words).
- **Pool loans.** Lent only from confirmed savings and repayments, never the
  round money. One flat charge set by the cycle's rules (Dura never suggests
  one), capped at the amount lent, due by the cycle's end; part payments any
  time. Every loan carries `money_lent`, `amount_paid_to_borrower` and
  `interest_rate_flat` (show them together), `annual_equivalent`, and above
  5% a year `high_annual_rate: true` with `rate_warning`, Legal's words: show
  them as they are.
- **Share-out.** Each member gets back her savings plus a share of the loan
  charges in proportion to what she saved, less anything she still owes. A
  line below zero (`still_owes`) blocks finalising until she pays or a
  write-off is agreed. The lines always add up to the pool.

## Objects

**Envelope**: `id, name, emoji, kind ("envelope" | "piggy"), color, position, group_id, owner_id,
owner_name, archived, currency_code, balance(_cents)` (`color` is one of the ten keys; `emoji` is for older clients
and may be null, the app doesn't show it); envelopes add `monthly_budget(_cents), spent_this_month(_cents),
needs(_cents), budget_state (null | "warn" | "over")`; a savings goal adds
`goal(_cents), goal_name, goal_due_on, goal_percent, goal_remaining(_cents),
goal_monthly(_cents), goal_state ("ahead" | "behind" | "reached" | null)`. The
piggy always carries them; any other envelope carries them once it has a goal.
One goal per envelope, and progress is the envelope's own balance: putting money
in is an ordinary move, and undoing the move drops progress. `goal_monthly` is
what to put in a month to land on `goal_due_on`; `goal_state` compares the
balance with a straight line from the day the goal was set to that date.
Goals also carry `goal_set_on`, `goal_projected_month` (`"2027-03"`: when the
pace since `goal_set_on` reaches the target; null when reached, under 7 days
in, or not growing) and `goal_contributions`, null unless more than one person
could have put money in (never in a private pocket or a one-member household):

```json
"goal_contributions": {
  "counted_since": "2026-11-01",
  "members": [{ "member_id": 3, "first_name": "Rudo", "current_member": true, "color": "#2F7F86",
                "amount_cents": 25000, "amount": "$250.00" }],
  "already_there_cents": 4000, "already_there": "$40.00",
  "spent_cents": -1500, "spent": "−$15.00",
  "other_cents": 0, "other": "$0.00"
}
```

Derived from the ledger, never stored. Counted from the start of
`goal_set_on` (changing a goal's target or date restarts it). Undone entries
and their undos never count. Moves and cash-ins into or out of the envelope
count for the member they are attributed to (`attributed_to_member_id` on the
move), else the member who recorded them, so each member's figure is net of
what they took out (it can be negative). Spends paid from the envelope and
settles are `spent`, never charged to one person. Cash-count corrections,
loans and write-offs are `other`. What the envelope held before
`counted_since` is `already_there`. `already_there + members + spent + other`
equals `balance`. Every current member is listed (in join order, each with a
fixed `color`); someone who has left is listed only while their figure is not
zero.

**Entry**: `id, kind, occurred_at, note, summary, created_by {id, first_name},
attributed_to {id, first_name} (null unless someone recorded another member's money), undone,
reversal_of_entry_id, has_receipt, receipt_count, postings [{account: "envelope" | "external",
envelope_id | external, currency_code, amount(_cents)}]`, plus `spend {budget_envelope_id,
paid_from_envelope_id, borrowed, category, receipt_scan_id, currency_code, amount(_cents)}`,
`cash_in {funding_source_id, funding_source_name, currency_code, electronic_currency_code,
electronic, cash, exchange_cost}` or `exchange {from_envelope_id/name, to_envelope_id/name,
from_currency_code, to_currency_code, from_amount(_cents), to_amount(_cents), fee(_cents),
rate, inverse_rate, rate_text}` (`kind: "exchange"`; `rate` is to-units per from-unit,
to four decimals at most). Postings net to zero in each currency.
`summary` is one plain-English line, ready for a chat message.

**Envelope group**: `id, name, position, envelope_ids, envelope_count, cash(_cents)`
(the active envelopes in it, in table order, and the cash they hold). The table
(`GET /households/:id`) includes `groups` too.

**Loan**: `id, kind ("personal" | "joint"), status ("pending" | "declined" | "cancelled" | "open" | "closed"),
behind, purpose, label, borrower {id, first_name} (null for joint), borrower_name, requested_by,
destination_envelope_id/name, money_lent(_cents), amount_paid_to_borrower(_cents), interest_rate_flat(_bps),
annual_equivalent(_bps), high_annual_rate, interest(_cents), total(_cents), months, start_on`; once paid out
also `paid(_cents), forgiven(_cents), remaining(_cents), due_now(_cents), next_due` and, when closed,
`interest_paid(_cents)`; then `decided_by, decided_at, decision_note, created_at, disbursed_at, closed_at,
cancelled_at, you_can {approve, decline, cancel, repay, forgive, skip, reschedule}`. One loan adds
`schedule [{position, due_on, amount, paid, forgiven, outstanding (each with _cents)}]` and
`history [{id, kind, at, by, amount(_cents), summary, note, entry_id}]`.

**Mukando entry**: `id, kind, status ("pending" | "confirmed" | "disputed" | "reversed"), summary,
amount(_cents), occurred_on, cycle, month, member {id, first_name}, from_location, to_location
{id, label, kind}, loan_id, reverses_id, recorded_by, waiting_on [{id, first_name}]`; a contribution
adds `round(_cents), savings(_cents)`; one entry adds `note, confirmations [{member, state, decided_at, note}]`.

**Mukando loan**: `id, cycle, borrower, state ("pending" | "open" | "repaid" | "void"), money_lent(_cents),
amount_paid_to_borrower(_cents), interest_rate_flat(_bps), annual_equivalent(_bps), high_annual_rate,
rate_warning, charge(_cents), total(_cents), repaid(_cents), repayments_waiting(_cents),
settled_from_share_out(_cents), left_to_repay(_cents), lent_on, due_on, past_due_date`.

**IOU**: `debtor_envelope_id/name, creditor_envelope_id/name, currency_code, amount(_cents), summary`.

**Bill**: `id, name, currency_code (its envelope's), amount(_cents), due_on, repeat, note, envelope_id, envelope_name, archived,
split ("everyone" | "equal" | "custom"), responsible [{user_id, first_name, share(_cents)}]`;
one bill adds `occurrences [{id, bill_id, bill_name, due_on, amount(_cents), paid(_cents),
remaining(_cents), state, skipped, overdue, shares [{user_id, first_name, share(_cents),
still_due(_cents)}], payments [{entry_id, amount(_cents), undone, paid_by {id, first_name}}]}]`.
`GET /households/:hid/bills` adds `month {starts_on, ends_on}`, `member_id`, `totals
{committed(_cents), paid(_cents), still_due(_cents), carried_over(_cents)}` (home currency),
`members [{user_id, first_name, committed(_cents), paid(_cents), still_due(_cents)}]`,
`paid_by_others(_cents)`, `totals_by_currency [{currency_code, committed, paid, still_due}]` and
`occurrences {overdue, due_soon, later, paid, skipped}`.

**Debt**: `id, name, kind, kind_label, lender, status ("active" | "paid_off" | "archived"),
balance(_cents), annual_rate(_bps), minimum_payment(_cents), monthly_interest(_cents), due_day, note,
closed_at, created_at`; one debt adds `history [{id, kind ("added" | "payment" | "corrected" |
"paid_off" | "archived" | "reopened"), on, by, amount(_cents), balance_after(_cents), summary, note,
entry_id}]`.
**Shopping list**: `id, name, envelope_id, envelope_name, archived, summary {items_to_buy,
items_ticked, items_without_estimate, still_to_buy(_cents), ticked_estimate(_cents),
envelope_cash_left(_cents), envelope_budget_left(_cents), over_envelope_cash, over_envelope_budget,
estimates_are_not_quotes}`; one list adds `items`. **Shopping item**: `id, list_id, name, quantity,
aisle, aisle_name, estimate(_cents), estimate_source, added_by, claimed_by, claimed_at, ticked,
ticked_by, ticked_at, ticked_from_receipt_scan_id, done, done_at, entry_id` (people are `{id, first_name}`).

**Expected income**: `id, name, currency_code (default: its funding source's), amount(_cents), funding_source_id, funding_source_name,
expected_on, repeat, note, archived`; one income adds `occurrences [{id, expected_income_id,
expected_income_name, expected_on, amount(_cents), received, overdue, received_entry_id}]`.
A plan adds `month {starts_on, ends_on}, expected_income {expected(_cents), received(_cents),
still_expected(_cents)}, bills {committed(_cents), still_due(_cents)}, left_after_commitments(_cents),
plan_not_balance, warnings [{code, message}]` (home currency) and `by_currency [{currency_code,
expected, received, still_expected, bills_still_due, left_after_commitments}]`. A payday plan adds `payday_on, allocated(_cents),
unallocated(_cents), lines [{envelope_id, envelope_name, reason, amount(_cents)}]`.

**Receipt scan**: `id, status, merchant, purchased_on, total(_cents), lines_total(_cents),
lines [{name, amount(_cents), envelope_id, envelope_name}], allocation, entry_ids, error, page_count`.

## Rules for clients and agents

- Resolve envelopes by id. Names change; ids don't. Read `GET /households/:id`
  once and keep the map.
- Send an `Idempotency-Key` on every write you might retry.
- Show the `summary` and the new balances back to the person; don't recompute
  balances yourself.
- Never add amounts of different currencies, and never invent an exchange
  rate: record an exchange with the two amounts the person gives you, or a
  rate they gave. A `≈` figure is for display, never for a decision.
- Mukando: confirm, dispute, swap and keeper answers, write-offs and the
  share-out are people's decisions. Show the person what is waiting; act
  only on her answer for that one entry.
- Never put a token in a URL, a chat message or a commit. Use one token per
  app or agent so each can be revoked alone.
