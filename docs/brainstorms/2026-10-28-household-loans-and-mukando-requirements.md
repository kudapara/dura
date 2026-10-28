---
date: 2026-10-28
topic: household-loans-and-mukando
---

# Household loans and mukando

## Summary

Dura gains one loan engine (a principal, a rate, a monthly schedule) used twice.
Phase 1 lets a household borrow from its own piggy, either one member personally or the household jointly, with another member's approval and repayments built into the monthly cash-in.
Phase 2 adds mukando: a savings group spanning households, with a keeper who records, members who confirm, a rotating payout, a loan book, an end-of-cycle share-out, and a record of where every dollar physically sits.

---

## Problem Frame

Many households in Zimbabwe and the diaspora avoid bank credit by lending to themselves.
The Paradzayi household uses its piggy this way.
Kuda took $2,000 from the piggy for a phone and repaid it over 12 months with 10% interest.
When the couple is cash-strapped before a date night, they borrow jointly from the piggy and repay later.
Most of these loans are personal; some are joint.

Dura cannot represent any of this today.
Taking cash out of the piggy looks like savings lost, with no record that it is owed back.
The existing envelope IOUs (PRD §5.2) are incidental: they arise when one envelope's cash pays another's expense, carry no interest and no schedule, and are settled whenever.
A deliberate loan with terms has nowhere to live, so the repayment discipline lives in people's heads.

The same pattern runs between households.
Kuda's wife runs a mukando with her sisters on paper.
It mixes a rotating payout (everyone contributes, one member takes the pot in turn) with a lending pool (members borrow at interest, profit is shared at cycle end).
One sister keeps the book, the others confirm entries, and they also need to know where the money physically is: cash held by a named sister, or a balance in a named sister's bank or mobile-money account.
Paper gives no shared view, no confirmation trail, and no running balance per custodian.

---

## Actors

- A1. Borrowing member: a household member taking a personal loan from the shared piggy, repaid from their private pocket.
- A2. Household: the shared household taking a joint loan from its piggy, repaid from the monthly budget.
- A3. Other household members: approve or decline loan requests, see each loan and its repayments, and never see the borrower's pocket.
- A4. Mukando keeper: the member who records contributions, payouts, loans, repayments and handovers for the group.
- A5. Mukando member: confirms or disputes entries that involve her, borrows from the pool, receives a payout in her turn.

---

## Key Decisions

- **Household loans ship first.** Kuda uses them today, they stay inside one household, and they prove the loan engine before people outside the household depend on it.
- **One loan engine for both phases.** A mukando loan is a household loan with sisters in place of the piggy and the pocket; building it once avoids two sets of interest and schedule rules.
- **Every piggy loan needs another member's approval.** Personal and joint loans alike wait for one other household member to approve before any cash moves, so everyone shares in the decision and trusts the book.
- **Simple, fixed rules.** A loan's total is fixed when it is approved and is never recalculated: paying early, skipping a month or rescheduling never changes what is owed. Mukando starts from a short set of default rules (R37–R44) that anyone can follow without a calculator.
- **Flat interest, default 0%.** Flat matches how mukando and informal lending are reckoned on paper and is checkable by hand. Interest is an opt-in ("add interest"), not a field that greets every loan.
- **Interest flows to the lender.** In a household that is the piggy, so interest on a joint loan is forced saving and interest on a personal loan is fairness to the other members. In a mukando it is the pool's profit.
- **Repayment is part of the month, not a reminder.** Each due instalment appears as a row in the cash-in split and is covered before other envelopes, because a reminder is easy to skip.
- **The piggy shows cash and lent-out separately.** Milestones and goal progress count cash only, so lending never inflates savings and never looks like savings lost.
- **Family-flexible, fully logged.** Early payoff, a skipped month, a new schedule and forgiving part of a loan are all allowed, with no penalties, and every change is recorded. Only a member other than the borrower can forgive.
- **Mukando: keeper records, members confirm.** Every member needs a Dura account. This makes Phase 2 larger than a keeper-only book, but it matches how the group already works.
- **Custody is first-class in mukando.** Money always sits in a named location (cash with a member, or a member's named account), the same idea as Dura's physical envelopes applied to people.
- **Dura records; it never holds or moves money.** This is the product's identity and the basis of the legal position.

---

## Requirements

**Phase 1: taking a household loan**

- R1. A member can lend from the piggy to themselves (personal loan) or to the household (joint loan).
- R2. A loan records principal, term in months, flat interest rate (default 0%), start month and an optional purpose ("Phone", "Date night").
- R3. Before saving, Dura shows the monthly instalment and total repayable.
- R4. A personal loan's cash lands in the borrower's private pocket; a joint loan's cash lands in a household envelope the member chooses.
- R5. A loan cannot exceed the piggy's cash balance.
- R33. Every loan from the piggy, personal or joint, starts as a request that one other household member must approve before any cash moves.
- R34. The request shows the amount, term, rate, monthly instalment, total and purpose; the approver can approve or decline with an optional note, and the requester can cancel while it is pending.
- R35. The piggy's cash is checked again at approval, and the request is refused if the piggy no longer covers it.
- R36. In a household with one member, no approval is needed.

**Phase 1: repaying**

- R6. Each month's due instalment appears as a repayment row in the cash-in split, and "Fill to budget" covers it first.
- R7. A joint loan is repaid from household envelopes into the piggy.
- R8. A personal loan is repaid from the borrower's pocket into the piggy.
- R9. A member can repay early, in part or in full, at any time; the agreed total does not change.
- R10. A member can skip a month or reschedule, which extends the schedule with no penalty.
- R11. Any household member other than the borrower can forgive any part of the remaining balance.
- R12. Every disbursement, repayment, skip, reschedule and forgiveness is recorded with who did it and when, and appears in the household's history.

**Phase 1: visibility**

- R13. The piggy card shows cash in the piggy and total lent out as separate figures.
- R14. Piggy milestones and goal progress count cash only.
- R15. Each open loan shows borrower, purpose, paid, remaining, next due date and whether it is behind.
- R16. Household members see a personal loan and its repayments but never the borrower's pocket balance or pocket entries.
- R17. A fully repaid loan closes and shows the interest the household paid itself instead of paying a lender.

**Phase 2: the group**

- R18. A member can create a mukando group, which spans households, has one currency and names one keeper.
- R19. The keeper invites members by email; each member needs a Dura account.

**Phase 2: simple rules**

- R20. The group's rules are set once at the start of a cycle and shown on one screen in plain words.
- R37. A cycle runs one month per member, so every member receives the pot once.
- R38. Every member pays the same contribution on the same day each month, in two parts: the round amount, paid to that month's recipient, and the savings amount, kept in the pool for loans (it may be zero).
- R39. The keeper sets the payout order at the start; two members can swap turns when both agree.
- R40. A loan from the pool carries one flat interest charge, a percentage of the amount borrowed set in the rules, and is repaid by the end of the cycle.
- R41. A missed contribution is shown as owed, with no fine.
- R42. At share-out each member gets back her savings plus a share of the interest the pool earned, in proportion to the savings she paid in.
- R43. Anything a member still owes at share-out, whether missed contributions or an open loan, comes out of her share.
- R44. Rules cannot change mid-cycle; a new cycle can start with new rules.

**Phase 2: recording and confirming**

- R21. The keeper records contributions, payouts, loans, repayments and handovers.
- R22. Each entry that involves a member asks her to confirm or dispute it.
- R23. Unconfirmed entries show as pending and are kept out of confirmed totals.
- R24. A disputed entry is flagged to the keeper, who corrects it by reversing and re-recording; nothing is edited in place.

**Phase 2: rotation, loans and share-out**

- R25. The rotation shows each member's payout month and, per month, who has paid and who is missing.
- R26. Members can borrow from the pool on the Phase 1 loan engine, with the group's rate.
- R27. At cycle end Dura computes each member's share-out by the group's method and shows it before the keeper finalises it.

**Phase 2: custody**

- R28. Every amount in the pool sits in a named location: cash held by a named member, or a named account belonging to a named member.
- R29. Every contribution records the location it landed in; every payout and loan records the location it left.
- R30. Location balances always sum to the pool total.
- R31. A handover between two locations needs confirmation from both custodians.

**Phase 2: each member's view**

- R32. Each member sees her own position: contributed, owed, payout month and expected share-out, plus the pool total by location.

**Legal conditions (gate ids from the legal memo)**

- R45. Every loan record and export shows money lent, amount paid to the borrower and the flat interest rate together (L-1).
- R46. Total interest can never exceed the principal; Dura refuses such a loan and adds no compounding, fines or interest on skipped months (L-2, L-4).
- R47. Wherever a rate is set, Dura shows its annual equivalent and warns above a threshold; required in Phase 2, optional in Phase 1 (L-3, T-3).
- R48. Dura never suggests a rate and never charges a fee linked to a loan (L-5).
- R49. Mukando groups are invite-only, only joined members can contribute or borrow, and a group has at most 30 members (L-6).
- R50. The keeper can record nothing about an invited member until she has joined and consented; an invite holds only an email and lapses after 30 days (D-3).
- R51. Custody locations are labels only, and anything that looks like an account number is refused (D-4).
- R52. A group never sees any member's household or pocket data (D-5).
- R53. A member can leave: she can export her records, and after the cycle closes her data is pseudonymised (D-6).
- R54. Mukando data is never sent to the AI coach unless the group opts in (D-7).
- R55. Mukando screens carry a "money records only" footer, and the keeper confirms the group is a closed circle when creating it (T-2, T-4).

---

## Key Flows

- F1. Personal loan (Kuda's phone)
  - **Trigger:** Kuda needs $2,000 for a phone.
  - **Actors:** A1, A3
  - **Steps:** Kuda requests $2,000 from the piggy over 12 months at 10% flat; Dura shows $183.33 a month and $2,200 total; his wife approves; the cash lands in his pocket; each month a "Repay piggy" row appears in his pocket's cash-in; the piggy shows the lent-out figure falling.
  - **Outcome:** After 12 repayments the loan closes and the piggy holds $200 more than before the loan.
  - **Covered by:** R1–R4, R6, R8, R13, R16, R17, R33, R34
- F2. Joint loan (date night)
  - **Trigger:** The couple is short for a night out.
  - **Actors:** A2, A3
  - **Steps:** One member requests $80 from the piggy for the household into "Fun money", 0% over 2 months; the other approves; the next two household cash-ins carry a $40 repayment row.
  - **Covered by:** R1, R2, R4, R6, R7, R33
- F3. A mukando month
  - **Trigger:** Contribution day.
  - **Actors:** A4, A5
  - **Steps:** Each sister pays; the keeper records each payment and where it landed; each sister confirms hers; the month's recipient gets the pot and confirms receipt.
  - **Covered by:** R21–R23, R25, R28, R29
- F4. A mukando loan and handover
  - **Trigger:** A sister needs to borrow from the pool.
  - **Actors:** A4, A5
  - **Steps:** The keeper records the loan from a named location; the borrower confirms; if the cash moves from one sister to another first, both confirm the handover.
  - **Covered by:** R26, R29, R31
- F5. Share-out
  - **Trigger:** The cycle ends.
  - **Actors:** A4, A5
  - **Steps:** Dura computes each member's share by the group's rules; the keeper reviews and finalises; each member confirms what she received.
  - **Covered by:** R27, R32, R42, R43

---

## Acceptance Examples

- AE1. **Covers R2, R3.** Given $2,000 over 12 months at 10% flat, Dura shows $2,200 total and 11 instalments of $183.33 with a final instalment of $183.37.
- AE2. **Covers R5.** Given $800 cash in the piggy, a loan of $1,000 is refused with the available amount shown.
- AE3. **Covers R10.** Given a 12-month loan with month 4 skipped, the schedule ends one month later and the total repayable is unchanged.
- AE4. **Covers R13, R14.** Given a $3,000 piggy goal, $800 cash and $1,200 lent out, the piggy card shows both figures and goal progress is 27%, not 67%.
- AE5. **Covers R8, R16.** When Kuda repays $183.33 from his pocket, his wife sees "Kuda repaid $183.33 — Phone, 4 of 12" and the piggy rise by $183.33, and nothing about his pocket balance.
- AE6. **Covers R23.** Given the keeper recorded a $50 contribution from a sister who has not confirmed it, the pool's confirmed total excludes the $50 and the entry shows as pending.
- AE7. **Covers R30, R31.** When the keeper records a $200 handover from cash with Rudo to Tsitsi's EcoCash, both location balances change only after Rudo and Tsitsi both confirm.
- AE8. **Covers R33, R35.** Given Kuda requests $2,000 and the piggy holds $2,500, the piggy's cash and lent-out figures do not change until his wife approves; if she declines, nothing moves; if the piggy has dropped to $1,500 by the time she taps approve, the approval is refused.
- AE9. **Covers R9.** Given Kuda has paid $1,100 of a $2,200 loan, paying off early means paying the remaining $1,100.
- AE10. **Covers R42, R43.** Given four sisters each saved $240 over the cycle and the pool earned $80 in interest, each gets $260 at share-out; a sister with $100 of a loan still open gets $160.

---

## Scope Boundaries

**Deferred for later**

- Linking a mukando contribution to the member's own household books (a spend from her pocket or an envelope).
- Keeper-only mode for members without a Dura account (read-only link or WhatsApp summary).
- Reducing-balance (amortised) interest.
- Repayment reminders by email, WhatsApp or the weekly digest.

**Outside this product's identity**

- Holding, moving or paying out real money. Dura records; people move cash.
- Late fees, penalties, credit scores and collections.
- Lending to anyone outside the household or the mukando group.

---

## Dependencies / Assumptions

- Legal review is done (Muchiround company repo, `legal/deliverables/2026-10-28-dura-loans-mukando.md`): Phase 1 is clear, Phase 2 has conditions and no blockers. Its product gates are R45–R55.
- Dura-wide prerequisites before Phase 1 ships: a recorded written consent for all users (D-1), a Dura Privacy Notice (D-2) and Terms with a "money records only" clause (T-1). Dura has none of these today.
- Before Phase 2 goes beyond the pilot: counsel confirms the current statutory interest cap and the data-protection licence questions (F-1, F-2), and a breach runbook exists (D-8).
- Where the pilot members live is unconfirmed; members in the UK or EU may bring GDPR into scope (X-1).
- The mukando pilot is Kuda's wife and her sisters. The simple rules (R37–R44) are assumed to fit how they run it; check them against their paper book before Phase 2 planning.

---

## Outstanding Questions

**Deferred to planning**

- How deliberate loans relate to the existing derived envelope IOUs.
- Whether a personal loan's disbursement and repayment reuse the allowance pattern between household and pocket.
- How the CLI and API expose loans.

---

## Sources

- `PRD.md` §5.2 and F5: envelope IOUs are derived, never stored, and settled by moving notes back.
- `app/services/ious/calculator.rb`, `app/services/ledger/settle.rb`: the current interest-free IOU and settle logic.
- `app/services/ledger/pay_allowance.rb`: the existing household-to-pocket transfer that keeps pocket balances private.
- `app/views/cash_ins/new.html.erb`, `app/javascript/controllers/cash_in_controller.js`: the cash-in split with "Fill to budget" and "Rest to piggy".
- `app/models/gamification/evaluator.rb`: piggy milestones computed from the piggy's percentage of its goal.
