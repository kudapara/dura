---
date: 2026-12-11
topic: multi-currency
---

# Multi-currency (USD / ZiG / Rand)

## Summary

Dura keeps one double-entry book, but an envelope stops being implicitly in the household's currency: each envelope holds exactly one currency, and the household keeps a home currency for display.
Every change of currency is an explicit `exchange` entry at a rate the household enters, and the ledger records the amounts that actually changed hands, never a computed conversion.
No posting mixes currencies inside an envelope, no past entry is ever revalued, and every total that crosses currencies is shown per currency first and only then as a clearly labelled approximate home-currency figure.
Existing single-currency households see no behaviour change.

This document is a design only.
No code is written and no build card is created until Kuda picks a model.

**What this document answers:** Q1 real-world cases → §Real-world cases; Q2 model options → §Model options; Q3 rates → §Rates; Q4 money value object → §Money value object; Q5 migration and compatibility → §Migration and compatibility; Q6 the cards now on the board → §Interaction with open cards; Q7 slices → §Slice plan.

---

## Problem Frame

Zimbabwean households hold money in more than one currency at once.
USD notes are the store of value and the price for many goods; ZiG notes and EcoCash ZiG cover daily small purchases and some salaries; Rand arrives from cross-border work, FNB accounts and trips to South Africa.
A single household can hold all three in the same week, and the street rate moves between them.

Dura's PRD v1 deliberately excluded this ("Multi-currency per household: one currency per household"), and the schema follows: `households.currency_code` / `currency_symbol` are the only currency in the book, every `postings.amount_cents` is a bare integer, and `Money` is cents plus a symbol.
The ledger already knows that a currency change costs something: a cash-in records `electronic_cents` and `cash_cents` and books the difference to `external:exchange_cost`.
But it can only express an exchange inside one currency.

Two services refuse to cross currencies today, which shows where the wall is:
`Ledger::PayAllowance` and `Loans::Disburse` both refuse when a private pocket's currency differs from the household's.
Every other posting assumes the same unit.

Without a design, people either record ZiG as if it were USD (the book stops matching the cash) or keep a second book outside Dura.

---

## Actors

- A1. Household member: records money on the web, enters the rate.
- A2. Counter: counts physical cash, envelope by envelope.
- A3. Agent (API / CLI token): records ordinary ledger work; never invents a rate on its own.
- A4. Piggy: an envelope pinned at position 1000, holding one currency.
- A5. Pocket owner: the person whose private pocket receives an allowance or a loan.
- A6. Mukando group: a separate book with its own single currency, not part of the household ledger.

---

## Key Decisions

- **D1. One currency per envelope (model a).** An envelope is a physical envelope with one kind of note in it. Mixed notes go in separate envelopes. This keeps `envelopes.balance_cents` a single number and every envelope's arithmetic exact.
- **D2. The household keeps a home currency.** `households.currency_code` / `currency_symbol` keep their names and become the home (reporting) currency. It is what the table, the digest and the API call "the household currency" today, so a single-currency household reads the same as before.
- **D3. Every currency change is an `exchange` entry.** It names the two envelopes, the amount that left, the amount that arrived, and therefore the rate. The rate is derived from the amounts, remembered for the next form, and displayed with its date.
- **D4. Rates are the household's, never fetched.** The street rate is the one a household can transact at. No official rate is fetched, and no float is ever used: rates are exact integer ratios.
- **D5. The balanced-ledger invariant becomes per currency.** For every entry and every currency in it, the postings sum to zero. A single-currency entry is checked exactly as today.
- **D6. No cross-currency IOU in v1.** A spend's budget envelope and cash envelope share a currency. Paying across currencies is "exchange, then pay".
- **D7. The piggy holds one currency** and only accepts that currency; foreign cash is exchanged first.
- **D8. Never add across currencies in the book or the coach.** Converted figures are for display only, labelled "≈", with the rate and the date it was set.
- **D9. Money carries its currency.** A currency registry holds code, symbol and minor units, and money values are integer minor units plus a currency. Two decimals is a property of the currency, not of the code.
- **D10. The API stays v1 with additive fields.** No existing field changes meaning for a single-currency household.

---

## Real-world cases (Q1)

Each case says what the household does and what Dura does under the recommended model.

- **C1. Three currencies in one table.** USD notes sit in Groceries, ZiG notes in Transport, and EcoCash ZiG is the electronic balance behind Airtime.
  Dura keeps one envelope per currency, so each balance is exact, and the table shows `$120.00`, `ZiG 3,400` and `R200` as separate lines.
- **C2. A ZiG price paid from a USD envelope, with change.** A 10 ZiG item, a $1 note handed over (worth 30 ZiG), 20 ZiG back.
  Dura records an exchange of $1 for ZiG 30 (rate 30), then a 10 ZiG spend. The USD envelope is down $1 and the ZiG envelope up 20, which is exactly what the pocket holds.
- **C3. A ZiG price paid from a USD envelope, no change.** A 25 ZiG item, $1 handed over, nothing back.
  The exchange is $1 for ZiG 25, so the rate recorded is 25, not the market 30. The book records the rate of that transaction, and the household can see it was a bad one.
- **C4. Change given in another currency.** Same as C2: the change is the second leg of the exchange. If the change is USD, there is no exchange at all, just a USD spend.
- **C5. Cash-in from an FNB Rand account.** Either the Rand stays Rand (a Rand envelope and a Rand cash-in; no exchange) or it is changed for USD cash: the cash-in has `electronic_currency_code = ZAR` and the cash is USD, so the entry carries the rate the bank or changer gave.
- **C6. Counting cash.** A count is per envelope and therefore per currency: counted and expected are both in the envelope's currency. Counting a mixed envelope is not possible in v1 (split it first).
- **C7. Allowance to a pocket in another currency.** Refused today by `Ledger::PayAllowance`. In v1 the offer is "exchange first", then the allowance is same-currency.
- **C8. A piggy loan while the borrower's pocket is in another currency.** Refused by `Loans::Disburse` for the same reason; the same exchange-first offer applies. The refusal still tells the payer nothing about the pocket.
- **C9. A bill priced in ZiG, paid from a USD envelope.** The bill belongs to a ZiG envelope; paying it needs ZiG cash, so the household exchanges first. The bill never stores a rate.
- **C10. The street rate moves.** Yesterday 30, today 32. Nothing already recorded changes. The "≈" total uses the latest rate and says so: `≈ $412.30 (ZiG at 32 per $1, set 11 Dec)`.

---

## Model options (Q2)

Three shapes are on the table. All three were checked against the same seams: the zero-sum trigger, `Ious::Calculator`, `Ledger::ReconcileCount`, the piggy, `Ledger::Snapshot`, `Households::Export`, `Api::Serializer` and `cli/dura`.

### (a) Currency per envelope, exchange as an entry — **recommended**

An envelope has a currency. Postings carry the currency of the envelope (or of the external leg). An exchange is an entry with two balanced legs.

| Seam | What happens |
|---|---|
| Balanced invariant | Becomes per currency: for each entry and currency, postings sum to zero. An exchange posts `Envelope A -X (USD)`, `External:exchange +X (USD)`, `External:exchange -Y (ZiG)`, `Envelope B +Y (ZiG)`. Each currency balances. |
| IOUs | Only between envelopes of one currency, which v1 enforces (budget and cash envelopes match). Cross-currency payment is exchange-then-pay, so the calculator keeps its SQL with a currency guard. |
| Cash counts | Per envelope, exact. `expected` is the envelope's balance in its currency. Mixed envelopes are out of scope. |
| Piggy | One currency; goal, milestones and `piggy_pct` are same-currency. Foreign cash is exchanged first. |
| Budgets | Per envelope in its currency. `need_cents` and `budget_pct` are same-currency and unchanged. Cross-envelope totals are per currency. |
| Insights | Per currency; a household total is a labelled conversion. The coach context carries the currency of every figure. |
| Exports | A `currency` column per posting and per envelope; exchange details exported. |
| API / CLI | Every money object gains `currency_code`; totals become per-currency groups; a new exchange write. Existing fields keep their meaning for single-currency households. |
| Size | L: a schema change on postings, plus every read model. But each slice is small and the book stays exact. |

The invariant stays a real double-entry check, the balance cache stays one number per envelope, and nothing needs revaluation.

### (b) One home currency plus a foreign amount and rate for reference

Everything posts in the home currency; the entry carries "paid ZiG 300 at 30" as metadata.

| Seam | What happens |
|---|---|
| Balanced invariant | Unchanged. |
| IOUs | Unchanged. |
| Cash counts | Only in home currency. A ZiG count must be converted at a rate the counter picks, so the count agrees with the book by construction, not with the cash. |
| Piggy | Home only. |
| Budgets | Home only. |
| Insights | Home only, with "valued at" caveats. |
| Exports | Additive foreign fields. |
| API / CLI | Additive foreign fields. |
| Size | S. |

It is cheap, but it fails the core case: a ZiG envelope has no real balance. Its home-currency value is frozen at the rate of the last entry. When the street rate moves, the book is wrong, and D8 (no silent revaluation) forbids fixing it automatically. The household would have to adjust constantly. This is a good *annotation*, not a multi-currency book.

### (c) Full multi-currency postings

A posting carries a currency and an envelope may hold several currencies at once; balances are per envelope per currency.

| Seam | What happens |
|---|---|
| Balanced invariant | Per currency, like (a), but an envelope can appear in several currencies. |
| IOUs | A debt is a set of currency amounts, or one currency with a rate fixed at settle time. Both need new rules. |
| Cash counts | Closest to reality: count each currency in the envelope. |
| Piggy | Can hold several currencies; the goal needs a currency, or a converted goal. |
| Budgets | A budget is a limit in one currency; spending in another needs a rate at spend time. |
| Insights | Every aggregate is a currency map. |
| Exports | Per-currency postings everywhere. |
| API / CLI | Every amount is a currency map. |
| Size | XL: effectively a new ledger, plus IOUs, snapshot, every service, loans, allowances and the UI. |

This is the correct destination if households really keep mixed notes in one envelope. It is not a v1.

### Recommendation

**Build (a).** It is the smallest model that represents a real ZiG or Rand envelope honestly, it keeps the double-entry invariant, and it does not revalue history.
Revisit (c) only if users say they keep mixed notes in one envelope; (a) can grow into (c) by adding a currency dimension to the balance later, because postings already carry a currency.
Do not build (b) beyond optional reference fields on a receipt or a note.

---

## Rates (Q3)

- **Who sets the rate:** the household. The street rate is what it can transact at; an official rate would make the book disagree with the cash.
- **Where it lives:** on the exchange itself, as the two amounts that changed hands. The rate is derived: `to_major = from_major x rate`. Nothing else stores it, so nothing can go stale or disagree.
- **Direction:** an exchange is stored as an ordered pair `from → to` with both amounts. The UI shows both readings (`1 USD = 30 ZiG`, `1 ZiG = $0.0333`) but one is entered. When USD is one side the default is "per $1", which is how people quote ZiG and Rand.
- **Remembered last rate:** the exchange form prefills from the most recent exchange for that pair (inverted exactly if only the other direction exists), and shows its date. There is no separate rate table to maintain.
- **No silent revaluation:** envelope balances never change when a rate changes. A household that wants to revalue does a cash count, which is a person's decision and books an adjustment.
- **Totals in the home currency:** the table, month summary, recap and coach show per-currency lines first. A converted total is a separate line, always prefixed `≈`, always naming the rate and the date: `≈ $412.30 (ZiG at 32 per $1, set 11 Dec)`. It is never used for budgets, IOUs, piggy progress or loan balances.
- **Rounding in a rate:** the amounts are exact, so the recorded rate is exact for that transaction. A computed prefill rounds half-up to the target currency's minor unit and stays editable.

---

## Money value object (Q4)

- **A currency registry**, one place: `Money::Currency` with code, name, symbol, minor units and a display template. At minimum USD (`$`, 2), ZWG (`ZiG`, 2), ZAR (`R`, 2), plus GBP, EUR and BWP to match today's allowed symbols. ZiG is ISO 4217 `ZWG`, numeric 924, with two minor units (RBZ, 2024).
- **`Money`** is a small immutable value: an integer count of minor units plus a currency. It parses and formats with the currency's own minor units, adds and compares only within one currency (and raises otherwise), and never holds a float.
- **`Money.format(cents, symbol:)`** stays as a compatibility shim while the ~80 `format_money` call sites and 12 view symbol sites move over. The shim assumes the household's currency, so existing screens do not change in one commit.
- **No floats:** parsing uses `BigDecimal` (as today), rates are `Rational` / integer pairs, and conversions use integer arithmetic with one explicit rounding rule.
- **Rounding rules:**
  1. The ledger never converts. An exchange records the exact amounts, so there is no rounding loss inside an entry.
  2. A prefilled amount is rounded half-up to the target's minor unit and is editable; what is saved is what the person confirmed.
  3. A display conversion rounds half-up and is labelled `≈`.
  4. A fee kept by a changer is a separate posting to `external:exchange_cost` in the currency it was kept in, never squeezed into the rate.
  5. ZiG cents are not issued as coins, but the book keeps two decimals (ISO 4217). The form may round to whole ZiG as a convenience the person confirms.
- **Symbols:** the registry carries the template, so `$12.50`, `R74.99` and `ZiG 300` are all correct without a branch.

---

## Migration and compatibility (Q5)

- **Align the code to the symbol a household already shows.** Today the symbol is what people see and the code is barely used. A household showing `ZiG` with code `USD` would start showing `$` if the code became authoritative. The migration sets the code from the symbol where the symbol maps to a known currency, so the display does not change. A household can change it afterwards in Settings.
- **New columns, backfilled, no rewrite:** `envelopes.currency_code`, `postings.currency_code`, `funding_sources.currency_code`, `cash_ins.electronic_currency_code` (defaults to the cash currency). Every existing row gets its household's currency. Rollback is dropping the columns and restoring the old trigger.
- **The trigger is replaced, not weakened:** the deferred zero-sum check becomes per currency. Every existing entry has one currency, so every existing entry still passes.
- **A guard the book needs:** a posting to an envelope must carry that envelope's currency (a trigger, a model validation, and a check in `LedgerVerifyJob`).
- **No behaviour change for a single-currency household:** same screens, same totals, same API fields. The only visible difference is new optional fields and the exchange feature.
- **API versioning:** v1 stays. Money objects gain `currency_code`; balances and totals that could cross currencies get per-currency groups; a new exchange endpoint is additive. A v2 is needed only if an existing field changes meaning (for example if `household.currency_code` stopped being the home currency).
- **Mukando is untouched:** a group already has its own single currency and its own book.

---

## Requirements

**The envelope and the book**

- R1. Each envelope has exactly one currency, defaulting to the household's home currency.
- R2. Each posting carries a currency; a posting to an envelope always carries that envelope's currency.
- R3. For every entry and every currency in it, the postings sum to zero (model validation and the deferred trigger).
- R4. The household's `currency_code` / `currency_symbol` remain the home currency for display.
- R5. An envelope's balance is always in its own currency, and every screen that shows it shows its currency.

**Exchanging**

- R6. A member can record an exchange between two envelopes: how much left, how much arrived, an optional note.
- R7. An exchange is an entry (kind `exchange`) with a detail naming both envelopes and both amounts, so it appears in history, the export and the broadcast, and can be undone by the normal reversal.
- R8. The rate is derived from the two amounts, displayed both ways, and prefilled from the last exchange for that pair with its date.
- R9. The exchange can book an optional fee to `external:exchange_cost` in the currency the fee was kept in.
- R10. The exchange form shows the effective rate before saving, and refuses an exchange of zero or of the same envelope.

**Spending and cash-in**

- R11. A spend's budget envelope and cash envelope must share a currency; when they do not, the UI offers exchange-then-pay.
- R12. A cash-in's splits must all target envelopes of the cash currency; the electronic amount may be in another currency, in which case the entry carries the exchange.
- R13. A funding source has a currency, so "FNB Rand" is Rand by default.

**IOUs, piggy, loans and allowances**

- R14. An IOU exists only between envelopes of one currency; `Ious::Calculator` refuses or ignores mixed pairs.
- R15. The piggy holds one currency and only accepts moves of that currency; foreign cash is exchanged first.
- R16. An allowance or a piggy loan to a pocket of another currency is refused with the existing privacy-safe message, and the web offers exchange-first.
- R17. A loan and its repayments are in the piggy's currency.

**Counts, budgets, insights**

- R18. A cash count is in the envelope's currency and its adjustment posts in that currency.
- R19. Budgets are per envelope in the envelope's currency; a budget percentage never mixes currencies.
- R20. The month summary, recap and coach show per-currency figures and never add across currencies.
- R21. Any converted figure is labelled `≈`, with the rate and the date it was set.
- R22. Changing a rate never changes a stored balance or a past entry.

**Agents and exports**

- R23. The API and CLI accept a currency for each amount (explicit or implied by the envelope) and return the currency with every money value.
- R24. No agent invents a rate: an exchange needs both amounts or a rate the person supplied.
- R25. The CSV export carries a currency column, and the JSON export carries the currency of every envelope, posting and exchange.
- R26. The receipt reader is told the currency of the receipt, not just the household's, and never converts without confirmation.

---

## Key Flows

- F1. Paying a ZiG price from a USD envelope
  - **Trigger:** a 10 ZiG item, paid with a $1 note, 20 ZiG change.
  - **Actors:** A1
  - **Steps:** Spend 10 ZiG from Transport; there is not enough ZiG cash; Dura offers "Change $1 to ZiG at 30"; the member confirms; Dura books the exchange ($1 out of the USD envelope, ZiG 30 into the ZiG envelope) and the 10 ZiG spend in one sheet.
  - **Outcome:** USD down $1, ZiG up 20, the spend counted against the ZiG budget. Two entries, both visible.
  - **Covered by:** R6–R10, R11
- F2. Rand cash-in
  - **Trigger:** R1,000 arrives in the FNB account.
  - **Actors:** A1
  - **Steps:** The funding source is Rand; the member keeps it in Rand (a Rand envelope) or changes it to USD cash at the bank's rate.
  - **Outcome:** Either a Rand cash-in with no exchange, or a cash-in whose electronic leg is Rand and whose cash leg is USD, with the rate recorded.
  - **Covered by:** R12, R13
- F3. Counting a ZiG envelope
  - **Trigger:** the ZiG notes are counted.
  - **Actors:** A2
  - **Steps:** Count in ZiG; expected is the envelope's ZiG balance; a difference needs a reason and books a ZiG adjustment.
  - **Outcome:** The envelope matches the notes, in ZiG.
  - **Covered by:** R18
- F4. An allowance across currencies
  - **Trigger:** paying a $20 allowance from a ZiG envelope.
  - **Actors:** A1, A5
  - **Steps:** The allowance is refused (privacy-safe); the web offers "change ZiG to $20 first"; after the exchange the allowance is same-currency and goes through.
  - **Outcome:** The pocket receives USD, and the payer learns nothing about it beyond the refusal.
  - **Covered by:** R16
- F5. The table with three currencies
  - **Trigger:** the household holds USD, ZiG and Rand.
  - **Actors:** A1
  - **Steps:** Open the table.
  - **Outcome:** Per-currency totals, then `≈` home totals each naming its rate and date.
  - **Covered by:** R20, R21

---

## Acceptance Examples

- AE1. **Covers R3.** Given an exchange of $1 for ZiG 30, the entry's USD postings sum to 0 and its ZiG postings sum to 0; the trigger accepts it.
- AE2. **Covers R3.** Given an exchange entry edited to $1 for ZiG 30 with the ZiG leg deleted, the deferred trigger rejects the commit.
- AE3. **Covers R2, R7.** Given an exchange from Groceries (USD) to Transport (ZiG), the Groceries balance falls by 100 cents and Transport rises by 3,000, and history shows "Changed $1 to ZiG 30".
- AE4. **Covers R8.** After an exchange at 30 ZiG per $1 on 9 Dec, the next exchange form for the same pair prefills 30 and shows "last used 9 Dec".
- AE5. **Covers R11.** Given a ZiG budget envelope and a USD cash envelope, the spend is refused with an offer to exchange first.
- AE6. **Covers R14.** Given an IOU pair across two currencies (only possible by a bad import), the calculator does not report it as an amount.
- AE7. **Covers R22.** Given a ZiG 3,000 envelope and a rate change from 30 to 32, every stored balance and past entry is unchanged; only the `≈` total changes and names 32.
- AE8. **Covers R20.** Given $100, ZiG 3,000 and R200, the table shows three lines and one `≈` line, never a bare sum.
- AE9. **Covers R25.** The CSV export has a currency on every posting row, and an exchange appears with both legs.
- AE10. **Covers R16.** An allowance from a ZiG household to a USD pocket is refused with the same message as today, and nothing about the pocket leaks.

---

## Interaction with open cards (Q6)

The board has four Dura feature cards open now. Each should be worded so multi-currency does not force a rewrite.

- **Bills (t_83d35af8).** A bill is paid from an envelope, so its amount is in that envelope's currency. Store `currency_code` on the bill (an envelope can be archived or changed, and a bill outlives it) and show committed / paid / still due per currency, never as one summed figure. If the paying envelope is in another currency, the payment is exchange-then-pay; the bill never stores a rate.
- **Income and payday plan (t_e62dd209).** An expected income has the currency of the account it arrives in, which may differ from the cash envelopes. Store `currency_code` on the expectation; the payday plan is per currency, and an exchange is one of its steps. The "left after commitments" figure is per currency or labelled `≈`.
- **Goals (t_cc5a189b).** A goal lives on an envelope, so its target is in that envelope's currency. Read the envelope's currency; do not add goal totals across envelopes.
- **Recap (t_bbe9667a).** A recap sums the month, so it needs per-currency sections or a labelled conversion. The share card already defaults to percentages and counts; if amounts are shown, they are per currency or explicitly `≈`.

The loans and mukando code needs no rewrite: mukando is a separate single-currency book, and a loan from the piggy is in the piggy's currency with the pocket match enforced.

---

## Slice plan (Q7)

Each slice is a future build card, only after Kuda picks a model. S ≈ a day, M ≈ a few days, L ≈ a week.

1. **S. Currency registry and `Money` value object**, with specs, and `Household#currency` reading it. No schema change, no behaviour change.
2. **M. Schema and invariant:** envelope / posting / funding-source / cash-in currency columns, backfill, per-currency trigger, posting-envelope guard, `LedgerVerifyJob` check. No UI change.
3. **M. Exchange entry:** the `exchange` kind and external account, the detail, the service, reversal, the sheet, rate prefill, and the inline "change then pay" flow.
4. **M. Reads and surfaces:** table, month summary, export, API and CLI per-currency totals and the `≈` line.
5. **M. Budgets, coach, digest and insights** per currency.
6. **S. Guards and messages:** IOU settle, piggy moves, allowances, loans, cash-in splits, all offering exchange-first where the web can.
7. **S each. The open feature cards** get their currency field (bills, income, goals, recap).

**Leave out of v1:** mixed-currency envelopes (model c); cross-currency IOUs; official or automatic rates; revaluation or an exchange gain/loss account; cross-currency allowance or loan payout; mukando changes; API v2; several budgets per envelope; per-currency piggy goals; receipt reading in a non-home currency (the confirm screen stays home-currency in v1, and the person edits).

---

## Scope Boundaries

**Deferred for later**

- Mixed notes in one envelope (the (c) model).
- Cross-currency IOUs, and a rate fixed at settle time.
- Exchange gain/loss, and any automatic revaluation.
- Foreign-currency piggy goals, allowances and loan payouts.
- Multi-currency mukando groups.
- An API v2.

**Outside this product's identity**

- Holding, moving or changing real money. Dura records; people change cash.
- Fetching official or market rates, or trading on them.
- Predicting the street rate.

---

## Dependencies / Assumptions

- Warren (Finance) reviews the money design before any build card.
- Legal (Harvey) reviews consent and Privacy Notice wording if a new money feature ships, as for any money feature.
- Design (Joan) reviews the exchange sheet and the per-currency table.
- A release article under /guides ships with the first user-facing slice.
- Built on `Ledger::Base`, `Entry::KINDS`, `Entry::EXTERNAL_ACCOUNTS`, `Ious::Calculator`, `Ledger::Snapshot`, `Households::Export`, `Api::Serializer` and `cli/dura`.
- No AI: the coach receives per-currency figures and never a rate it invented.

---

## Outstanding Questions

**Kuda's decisions (nothing is built until these are answered)**

- K1. Which model: (a) currency per envelope (recommended), (b) home currency with reference amounts, or (c) full multi-currency postings?
- K2. Must one envelope ever hold mixed notes? If yes, (a) is not enough and (c) or a later mixed-balance slice is needed.
- K3. Is the household's existing currency the home/reporting currency for the table, the piggy and the coach?
- K4. When a spend crosses currencies, does v1 force exchange-then-pay (recommended), or allow a cross-currency spend with a rate on the spend?
- K5. Does the piggy stay in the home currency in v1, or accept any currency with exchange-first?
- K6. Is a labelled `≈` total with the latest rate and its date acceptable, or should there be no converted total at all?
- K7. Do we align `currency_code` to the symbol each household already shows in a one-time migration (no visible change), or ask each household?
- K8. Is ZiG shown with cents (`ZiG 12.50`) or whole units by default?
- K9. Should mukando ever take the household's new currencies, or stay single-currency?
- K10. API: additive v1 fields (recommended) or a v2 now?

**Deferred to planning**

- Whether an exchange should be one entry or a linked pair.
- Whether the exchange sheet lives on the table, on the envelope, or both.
- How the recap and the weekly digest lay out several currencies on a phone.

---

## Sources

- `PRD.md` §2 (the multi-currency non-goal), §5.2 (postings, the zero-sum invariant, IOUs derived), §5.3 (the services).
- `app/models/money.rb`: today's cents-plus-symbol money.
- `app/models/entry.rb`, `app/models/posting.rb`: the kinds, external accounts and the zero-sum validation.
- `app/services/ledger/*`: `base.rb` (save-and-apply), `record_spend.rb`, `record_cash_in.rb` (electronic vs cash and exchange cost), `settle.rb`, `move_cash.rb`, `reconcile_count.rb`, `pay_allowance.rb`.
- `app/services/ious/calculator.rb`: the derived IOU and its netting.
- `app/models/household.rb`: `currency_code` / `currency_symbol` and `format_money`.
- `app/models/loan.rb`, `app/services/loans/disburse.rb`, `app/models/mukando/group.rb`: the other books that carry a currency.
- `app/services/households/export.rb`, `app/serializers/api/serializer.rb`, `cli/dura`, `docs/api.md`: the shapes that would grow a currency.
- `docs/brainstorms/2026-10-28-household-loans-and-mukando-requirements.md` and `2026-12-03-envelope-iou-forgiveness-requirements.md`: the house format and the piggy/IOU decisions.
- Reserve Bank of Zimbabwe, 2024: ZiG is ISO 4217 `ZWG` (numeric 924) with two minor units.
