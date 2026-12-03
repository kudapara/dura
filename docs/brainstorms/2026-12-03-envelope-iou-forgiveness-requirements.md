---
date: 2026-12-03
topic: envelope-iou-forgiveness
---

# Envelope IOU forgiveness

## Summary

Dura gains a way to write off what one envelope owes another.
A forgiveness cancels the debt, in part or in full, and moves no cash: every envelope balance stays exactly as it was.
The money left the creditor envelope when it was spent, so the loss stays where it happened and is simply recorded and shown instead of nagged about forever.
Only a person can forgive; an agent never can.

---

## Problem Frame

Envelope IOUs are derived, never stored: when one envelope's cash pays another envelope's expense, Dura records that the budget envelope owes the cash envelope.
The only way to clear it today is to settle, which moves notes back from the debtor to the creditor.
Some debts can never be settled.
The debtor envelope may be archived, the member who spent the money may have left the household, or the household may simply have agreed to let it go.
Then the IOU stays on the table and in the weekly digest forever, while the creditor's cash is already gone.

Deliberate loans already have this exit: any member but the borrower can forgive any part of a loan (loans R11, D4).
Envelope IOUs have none.
Without one, the only ways out are a fake settle (moving notes nobody really owed back), which corrupts where the cash is, or deleting the envelopes, which destroys history.

---

## Actors

- A1. Forgiving member: any household member who decides the debt will not be collected.
- A2. Debtor envelope: the budget envelope whose expense used another envelope's cash.
- A3. Creditor envelope: the envelope whose notes paid, which already carries the loss.
- A4. Agent (API/CLI): can read IOUs and record ordinary ledger work, but never forgives.

---

## Key Decisions

- **The creditor eats the loss, and has already eaten it.** Cash left the creditor envelope when the spend happened; the IOU is only the claim. Forgiving cancels the claim and posts nothing to any balance, so nobody pays twice. Making the creditor whole from the piggy or a bad-debt envelope is a separate policy and is not in this doc.
- **Any member can forgive.** Unlike a personal loan, this money never went to a private pocket; it is shared household cash, so there is no borrower to protect from themselves. The record always shows who forgave what.
- **Agents never forgive.** The same rule as loans: a token can record and read, but writing off a debt is a person's decision.
- **Partial is normal.** What is not forgiven stays owed and can still be settled or forgiven later.
- **It is an entry, not a deletion.** A forgiveness writes a ledger entry (kind `write_off`) naming both envelopes, the amount, who and when, so it appears in history and the export and can be undone by the normal reversal path.
- **Archiving is where dead debts come from, so archiving asks first.**

---

## Requirements

- R1. From the IOU list, a member can forgive what one envelope owes another, in whole or in part.
- R2. The form shows the full amount owed, pre-fills it, and accepts a smaller amount and an optional note.
- R3. A forgiveness records the two envelopes, the amount, who did it, when and the note, and appears in the household's history.
- R4. A forgiveness moves no cash and changes no envelope's balance.
- R5. The IOU falls by the forgiven amount; if the same pair borrows again later, the IOU rises again from zero.
- R6. What is not forgiven stays owed, and can be settled or forgiven later.
- R7. A forgiveness can be undone by reversing its entry, which restores the IOU.
- R8. Archiving an envelope that is part of an open IOU is refused until the IOU is settled or forgiven; an IOU that already involves an archived envelope can still be forgiven.
- R9. The month summary shows the month's forgiven total for the household.
- R10. No API token or CLI command forgives an IOU; only a member on the web can. Tokens still read the write-offs in the entries list.
- R11. The household CSV export includes each forgiveness: amount, from, to, who and when.
- R12. The IOU list and the weekly digest show a partly forgiven IOU at its remaining amount, and a fully forgiven pair disappears.

---

## Key Flows

- F1. Writing off a dead debt
  - **Trigger:** Transport owes Groceries $40 and the member who spent it has left the household.
  - **Actors:** A1, A2, A3
  - **Steps:** Open IOUs; the card shows Transport owes Groceries $40; tap Forgive; the form shows $40 pre-filled; keep $40, add the note "Agreed to let it go"; confirm.
  - **Outcome:** The pair disappears from the IOU list and the digest; history reads "Kuda forgave $40 of Transport's debt to Groceries"; every envelope balance is unchanged.
  - **Covered by:** R1–R5, R12
- F2. Part now, rest later
  - **Trigger:** The debtor envelope can pay some of what it owes.
  - **Actors:** A1
  - **Steps:** Forgive $15 of $40; the pair now shows $25; settle the $25.
  - **Outcome:** The pair clears, and the history shows both the forgiveness and the settle.
  - **Covered by:** R5, R6
- F3. Archiving an envelope
  - **Trigger:** A member tries to archive Transport while it owes Groceries $40.
  - **Actors:** A1
  - **Steps:** The archive is refused with the open IOU and links to settle or forgive it.
  - **Outcome:** Nothing is archived until the IOU is resolved.
  - **Covered by:** R8

---

## Acceptance Examples

- AE1. **Covers R4.** Given Transport owes Groceries $40 and their balances are $30 and $220, forgiving the whole $40 leaves the balances at $30 and $220 and removes the pair from the list.
- AE2. **Covers R5, R6.** Given $40 owed, forgiving $15 leaves $25 owed; settling $25 clears the pair.
- AE3. **Covers R5.** After a full forgiveness, a new $10 spend from Groceries' cash by Transport shows Transport owes Groceries $10.
- AE4. **Covers R7.** Reversing the forgiveness entry brings the $40 IOU back.
- AE5. **Covers R8.** Archiving Transport while it owes $40 is refused.
- AE6. **Covers R10.** An API token posting a forgiveness is refused, while a signed-in member on the web can do it.
- AE7. **Covers R9.** Forgivings of $15 and $40 in one month show $55 as that month's forgiven figure.
- AE8. **Covers R12.** Given $40 owed and $15 forgiven, the digest shows the pair at $25, and after the other $25 is forgiven it shows nothing.

---

## Scope Boundaries

**Deferred for later**

- Making the creditor whole from the piggy or a dedicated bad-debt envelope.
- Ageing hints or reminders on old envelope IOUs.
- Interest on envelope IOUs.

**Outside this product's identity**

- Collections, penalties or credit records.
- Any agent deciding on its own that a debt is dead.

---

## Dependencies / Assumptions

- Legal (Harvey) reviews the consent and Privacy Notice wording, and the Terms, before shipping: this is a new money feature.
- Design (Joan) reviews the IOU card and the forgiveness form before merge.
- A release article under /guides ships with it.
- Built on `Ious::Calculator`, `Ledger::Settle`, `Ledger::Base`, `Entry::KINDS` and the `tables/_ious` partial; the forgiveness precedent is `Loans::Forgive` (loans R11, D4).
- No AI: the coach never receives IOU or forgiveness records.

---

## Outstanding Questions

**Deferred to planning**

- Should the piggy be able to cover a forgiven debt? It needs its own rules (cap, approval, what happens to the piggy goal).
- Should an IOU be flagged after it is old, and should the digest stop listing it after some age?
- Does the forgiveness form live only on the IOU list, or also on an envelope's own page?

---

## Sources

- `app/services/ious/calculator.rb`, `app/services/ledger/settle.rb`: how an IOU is derived and today's only way to clear it.
- `app/services/ledger/record_spend.rb`: the spend that creates an IOU (budget envelope vs cash envelope).
- `app/models/entry.rb`: the entry kinds.
- `app/views/tables/_ious.html.erb`: where the IOU list is shown.
- `app/services/loans/forgive.rb`, `app/controllers/loans/forgivenesses_controller.rb`: the loan forgiveness precedent and its rules.
- `docs/brainstorms/2026-10-28-household-loans-and-mukando-requirements.md`: R11, R12 and D4.
