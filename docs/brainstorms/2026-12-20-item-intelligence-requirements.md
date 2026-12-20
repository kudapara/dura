---
date: 2026-12-20
topic: item-intelligence
---

# Item intelligence: knowing what the household buys

## Summary

Dura learns what a household buys item by item, not only how much each envelope spent.
Every bought line is tied to a product in the household's own catalogue and to the spend that paid for it.
From that record Dura can say how often a thing is bought, what it costs over time and where, draft the next shop, propose recurring bills, and point at what could be cut.
None of this is money: the ledger is unchanged, and every suggestion is a card a person confirms.

---

## Problem Frame

A household spends about $600 a month on groceries and at month end knows the transactions, not the items.
The aim is usually to spend less, and that needs an answer to "which things, and which of them are optional", which an envelope total cannot give.

Dura already reads receipts line by line and keeps the lines, but they are raw text.
"BAKERS INN BREAD 700G" and "Bread" are two strings, there is no quantity or pack size, and nothing reads the lines back to the household beyond a price estimate on the shopping list.
A spend recorded without a receipt has no items at all, and in Zimbabwe a large share of spending (market, tuckshop, kombi) never produces a receipt.

---

## Key Decisions

- **Identity lives in a household catalogue.** A product is "the plain thing bought", without brand, size or count. Two names are the same product when their meaningful words match (`Catalogue::Naming.key`). Each household has its own catalogue; nothing is shared between households.
- **One table of bought lines, whatever the source.** `purchase_lines` holds a line from a receipt, a finished shopping list or a hand-typed list of items, so every count reads one place.
- **A line belongs to the spend that paid for it.** It counts only while that entry is live. Undoing the spend removes its lines from every count; editing the spend carries them to the new entry.
- **Never money.** Recording lines changes no balance, and a failure to record them never stops a receipt being confirmed. A backfill picks up anything missed.
- **The model describes, a rule decides.** The receipt reader suggests the product, quantity and size. Matching to a product is the deterministic key, so the same name always lands on the same product, and a merge is remembered.
- **Nothing new goes to an AI company without the Privacy Notice saying so.** The notice lists what receipt reading and the coach receive. The catalogue and item-level purchases are not on that list, so they are not sent (see "Waiting on the Privacy Notice").
- **Coverage is shown, not hidden.** Dura states what share of an envelope's spend is itemised, because advice drawn from half the spend covers half the spend.
- **Forecasts are plain statistics.** Median gap between purchases and median price, per product. No model is asked to predict; a model may only word the result.
- **Suggestions are cards.** A drafted shop, a proposed bill and a need/nice-to-have tag are proposals a person confirms or corrects, through the coach's existing proposal cards. An agent never confirms them.
- **"Healthy" means financially sensible.** Nutrition advice is out of scope.

---

## Requirements

### S1. Catalogue and receipt lines

- R1. A household has a catalogue of products, each with a name and an aisle, unique by key within the household.
- R2. Confirming a receipt records one purchase line for every positive line that went to an envelope, on the spend for that envelope, with the line as written, shop, date, amount, currency, and quantity and pack size when known.
- R3. Lines that are not goods (tax, levies, delivery, deposits, discounts) and lines left without an envelope record nothing.
- R4. The receipt reader returns a product, a quantity and a size for each line. It is sent nothing it was not sent before.
- R5. A line the person confirms as read keeps the reader's description; a renamed or hand-added line is read from its name without an AI call.
- R6. Receipts confirmed before the catalogue existed are backfilled the same way, once.
- R7. Undoing a spend takes its lines out of all counts and keeps them as history. Editing a spend keeps its lines.
- R8. The full household export carries the catalogue and the purchase lines, and deleting a household deletes them.

### S2. Capture without a receipt

- R9. Finishing a shop from a shopping list records each ticked item as a purchase line on that spend. An item already ticked from a confirmed receipt is not recorded twice. Its amount is the item's estimate, scaled so the lines add up to what was paid, and is marked as estimated.
- R10. On any spend, a member can list what it was ("tomatoes, onions, airtime"), by typing or through the coach, with optional amounts. Amounts left out are shared from the remainder and marked as estimated.
- R11. A member can merge two products that are the same thing and split a line off a product it does not belong to. A merge moves every line and is remembered, so later receipts follow it.
- R12. Each envelope shows what share of its spend in a period is itemised.

### S3. What we buy

- R13. A page lists products for a period with times bought, total spent, typical price, typical gap between purchases and last bought, sortable by spend and by frequency, filterable by envelope and aisle.
- R14. A product page shows its purchases over time, its price trend in the household's own receipts, and its typical price per shop when it was bought at more than one.
- R15. Prices are compared per unit only between lines with a known quantity and a comparable size; otherwise per line.
- R16. The same reads are available to the API and the CLI, and to the coach once the Privacy Notice covers it.

### S4. Forecasts and drafts

- R17. A product bought at least three times has a rhythm: the median gap between purchases. It is due when that gap has passed since it was last bought.
- R18. Dura drafts the next shop: products due before the next payday, each with its typical price, and a total. The draft is a proposal that becomes shopping-list items when confirmed.
- R19. When the draft's total is more than the linked envelope's budget or balance, Dura says so and by how much.
- R20. Spends that recur like a bill (same shop or product, similar amount, a steady monthly or weekly gap, at least three times) are proposed as bills. Declining one is remembered.

### S5. Where to cut

- R21. Each product is classed by rhythm from the data: staple, regular, occasional or one-off.
- R22. Each product has a need or nice-to-have tag. Dura suggests it from the name and aisle with no AI call; a member's choice always wins and is never overwritten.
- R23. A view ranks, each with its monthly cost: nice-to-haves, products whose price has risen, products cheaper at another shop the household already uses, and small packs where a larger pack the household has bought costs less per unit.
- R24. Once the Privacy Notice covers it, the weekly insight and the coach may use these findings, and always state the itemised share they rest on.

---

## Waiting on the Privacy Notice

Section 5 of the notice lists exactly what receipt reading and the coach receive. Two things are built and switched off until a new version of the notice describes them:

- **The coach reading what the household buys** (`Coach::Tools::WhatWeBuy`). The class exists and is tested, and is in neither the chat's nor the weekly check-in's tool list.
- **Telling the receipt reader what the household already buys**, so it reuses product names. Not built in; the reader names products without it and the deterministic key does the matching.

Section 2 of the notice (what Dura keeps) may also want a line for the catalogue and the need or nice-to-have tag. All of this is a legal text change with a new consent version, so it is its own decision and its own change.

---

## Order

S1 first, because every month without it is history that cannot be recovered.
S2 next, since coverage decides how much the rest is worth.
S3, then S4, then S5. S4 and S5 need about three purchases of a product, so they become useful two to three months after S1 and S2 are live.

---

## Out of scope

- Nutrition or diet advice.
- Prices from shops, flyers or other households. Every figure is the household's own history.
- Barcodes and a shared product database.
- Any automatic payment, bill or list change without a person confirming it.

---

## Open questions

- Whether S2's estimated amounts should feed price trends or only frequency. Built as frequency only.
- Whether a pocket (a private household of one) should get S4 and S5, or only the shared household. Built for both: a pocket is a household.
- The drafted shop is a page with tick boxes that add to a shopping list, not a coach proposal card, because the coach may not read item-level purchases yet.
