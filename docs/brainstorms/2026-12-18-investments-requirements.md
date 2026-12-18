---
date: 2026-12-18
topic: investments
---

# Investments: money you pay away and keep track of

## Summary

Dura gains investments: things a household pays into over time and keeps, such as a stand, a car, or shares.
A payment leaves an envelope like any other cash going out, and the investment remembers it.
Each investment shows how much has gone toward the price, how much is left, what the extra costs (bank charges, platform fees, taxes) have added, and what the whole thing has cost so far.
The kinds of extra cost are a list each household can add to.

---

## Problem Frame

An envelope holds cash you have.
The only way to show that cash has gone is to spend it, and a spend is forgotten by the next month: nothing adds the instalments up.

A household that buys a stand on monthly payments wants the opposite.
The money is gone, but it has bought something, and they want to see the running total against the price.

Today the only way to get a running total is to make an envelope with a goal and move each payment into it.
That is what the Paradzayi family did for two stands: each envelope shows $525.55 "saved" toward $16,618.
It breaks three things:

- The table counts $1,051.10 as cash in envelopes when it is already with the seller, so the cash total and any cash count are wrong.
- The $525.55 is a $500.00 instalment plus $16.80 to the payment platform and $8.75 to the bank. Only $500.00 went toward the price, so the goal is overstated and the cost of paying is invisible.
- Nothing can answer "what will this have cost me by the end?".

Debts (owed outside Dura) cover the other side of some of these purchases, but a debt only knows a balance.
It has no price, no costs and no total, and shares or a unit trust are not a debt at all.

---

## Actors

- A1. Member: anyone in the household. Adds investments and records payments.
- A2. Agent (API/CLI): can do the same, as it can record a spend.
- A3. Paying envelope: the envelope whose cash a payment leaves.

---

## Key Decisions

- **An investment is not an envelope.** It holds no cash, so it is never in the cash total, a cash count, a move or a spend. It is its own record with its own page.
- **A payment is one ledger entry.** The whole amount leaves the paying envelope. The part toward the price goes to a new outside account, `investments`; the extra costs go to `expense`. The ledger still balances and undo works as for any entry.
- **Totals are derived, never stored.** What has been paid is the sum of the payments that have not been undone. Undoing a payment puts the cash back and the investment drops by itself. (A debt's balance is stored and has to be corrected by hand; this avoids that.)
- **Two questions on the payment form.** "How much went toward it?" and "Any extra costs?". The form adds them up and says what leaves the envelope.
- **Cost types are a household list, not code.** Dura starts each household with eight (bank charge, platform fee, legal fees, tax, VAT, capital gains tax, interest, insurance). A household adds its own. Each has one of four kinds (fee, tax, interest, other) so costs can be totalled by kind. The list is not tied to investments, so other features can use it later.
- **A price is optional.** With a price, the page shows progress and what is left (a stand, a car). Without one, it shows what has been put in (shares, a unit trust).
- **A cost-only payment is allowed.** VAT, transfer fees or capital gains tax paid at the end have nothing going toward the price.
- **Payments made before Dura count.** One figure, "already paid before", so a household part-way through a car plan starts at the right place.

---

## Requirements

- R1. A member can add an investment with a name and, optionally: who it is paid to, the full price, the planned monthly payment, a finish-by date, what was paid before Dura, the envelope payments usually come from, and a note.
- R2. A member can record a payment: the amount toward the investment, any number of extra costs each with a cost type, the paying envelope, a date, and a note.
- R3. A payment takes the total (amount plus costs) out of the paying envelope, as a spend would. The form shows the envelope's cash and the total leaving it.
- R4. A payment needs an amount or at least one cost; both may not be zero.
- R5. The investment page shows: paid toward it, left to pay (with a price), extra costs in total and per cost type, the total paid out so far, and what it will have cost in all (price plus costs so far).
- R6. With a planned monthly payment or a finish-by date, the page says what a month needs and when the price will be met at the planned rate.
- R7. The page lists every payment, newest first, with its costs, who recorded it and a link to the entry. It shows how much each member has put in.
- R8. Undoing a payment's entry returns the cash to the envelope and removes it from every figure on the investment.
- R9. An investment's money never appears as cash: not in the table's cash total, not in a cash count, and it cannot be spent from or moved out of.
- R10. The table shows the household's investments in their own section, each with what has been paid and its progress.
- R11. A household can add, rename and archive cost types. An archived type stays on the payments that used it.
- R12. The payment form offers the cost types used on that investment's last payment first, so the usual charges are one tap away.
- R13. An investment can be archived and reopened. Archiving keeps its history.
- R14. An investment has one currency, the paying envelope's. Paying from another currency is refused: change the money first.
- R15. Activity, the entry page, the CSV export, the API and the CLI all show investment payments, with the amount and the costs apart.
- R16. The month summary shows what was paid into investments that month, apart from spending.

---

## Key Flows

- F1. Buying a stand on instalments
  - **Trigger:** A member has signed for a stand at $16,618 and paid the first $500.
  - **Steps:** Money, Investments, Add; name "Stand 7001", paid to "Rawson Properties", price 16,618, monthly 265, finish by December 2032. Record a payment: 500 toward it, platform fee 16.80, bank charge 8.75, from Business Income.
  - **Outcome:** Business Income falls by $525.55. The stand shows $500.00 paid of $16,618.00, $16,118.00 left, $25.55 in extra costs, $525.55 paid out so far, and $16,643.55 as what it will have cost in all.
  - **Covered by:** R1-R5
- F2. Next month
  - **Steps:** Record a payment. Platform fee and bank charge are already offered; fill in the three amounts.
  - **Covered by:** R12
- F3. Tax at the end
  - **Steps:** Record a payment with nothing toward the price and one cost, VAT.
  - **Outcome:** Extra costs and the total rise; paid toward the price does not.
  - **Covered by:** R4, R5
- F4. A mistake
  - **Steps:** Undo the payment from Activity or the investment's history.
  - **Outcome:** The envelope has its cash back and the investment no longer counts the payment.
  - **Covered by:** R8

---

## Scope Boundaries

Left out of this first version, on purpose:

- What it is worth now, and gain or loss.
- Selling, or money coming back (dividends, a refund).
- Interest worked out from a rate. Interest is entered as a cost when it is charged.
- Costs worked out as a percentage of the payment.
- Editing a payment's amount. Undo it and record it again.
- Moving the existing 10X envelopes over. Each is one payment recorded from the envelope, dated 18 December.
- The payday planner and bills do not yet know about a planned monthly payment.

---

## Open Questions

- The name. "Investments" is the word the Paradzayi family already uses for the group; a car on payments stretches it. "Assets" was the alternative.
