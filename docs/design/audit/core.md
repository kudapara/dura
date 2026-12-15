# Dura UI/UX audit: the core money loop

Scope: the home table (`/`), its header, IOU strip, envelope cards in all four table styles, piggy, stamps, dock, bottom sheet, and the flows reached from them: cash in, spend, move, count, count everything, allowance, settle, forgive, envelope page, new and edit envelope, arrange, activity, entry page, pocket, receipt scan, month summary, recap, coach, the welcome tour and the "Learn the table" checklist.

Source checked: `/home/kuda/work/dura-wt-baseline` (main). App: `http://127.0.0.1:3047` as demo@kitchentable.test.
Screenshots are in `/tmp/claude-1000/-home-kuda/81a46ca9-1df7-4250-b172-5e9ea034910b/scratchpad/audit/core/`. Names are `<screen>-<light|dark>[-<width>].png`. Files without a width were taken at 390 px.

Notes on method:
- `long-names-light-390.png` was made by replacing the text of the first card, the header total and the IOU in the live DOM with a 48-character name and 7-figure amounts. It uses the real CSS, but the data is not real.
- The demo data changed while I worked because other agents use the same household. The piggy went from $170 to "$130 in cash, lent out $40". Figures differ slightly between shots.
- A "Bullet Warnings" badge from the development server shows in the bottom-left corner of some shots. It is not part of the product. Ignore it.

---

## 1. Summary: the five changes that matter most

1. **Make "record a spend" a one-sheet, two-tap action from the dock.** Today a spend takes at least 4 taps plus typing, and it can't be started from the dock at all: table → card → Spend → amount → Pay. The dock offers Cash in, Coach and Activity, so the most frequent action has no global button. Put a primary **Spend** button in the centre of the dock. It should open one sheet: a large amount keypad, then the envelope chosen from a row of chips, with the last envelope used selected first. Cash in moves to second place. See F1 and §3.
2. **Fix the header.** Five 44 px icon buttons (`tables/_header.html.erb:20-27`) squeeze the household name and the total into a column about 120 px wide. "Demo family's table" breaks over three lines, "$166.50 in / envelopes" breaks in the middle of the phrase, and the sub-line runs to six lines (`t-top-light-390.png`). The table's single most important number therefore has the weakest layout. Give the total a full-width row of its own and move secondary icons into one menu. See F2.
3. **Repair the broken states in the money forms.** On every count sheet, "Counted and correct" shows before anything is typed. It also shows next to "Accept as an adjustment" when the count differs, because `.btn{display:inline-flex}` overrides the `hidden` attribute (`application.css:303`, `cash_counts/_form.html.erb:25`; `sheet-count-light-390.png`, `count-diff-light-390.png`, `countall-light-390.png`). A move of 9,999 out of an envelope that holds $89.50 gave no feedback at all (`move-sheet-err-light-390.png`). Money inputs lose their currency sign once you type. See F3–F6.
4. **Build a real desktop layout.** Everything is a 560 px column (`.wrap{max-width:560px}`, `.panel{max-width:560px}`), and outside the Settings style picker no media query is wider than 420 px. At 1280 px the table is a narrow strip with empty margins and the "sheet" is a bottom drawer on a wide monitor. The new layout: a left rail for navigation, the envelopes in a grid, and a right column for the open envelope or form. See F20 and §3.
5. **Replace the skeuomorphic table with one flat system and a single clear hierarchy per screen.** Today every surface competes: wood grain, kraft paper, tape, wax seal, handwritten font, tilted cards, dashed borders, gold check seals. The amount and "left to spend", the two things users come for, are set in a handwriting font at 15–17 px on a tag tilted by -1.2°. Under the new direction, a card has one big number (what's left) and one bar. Everything else is secondary type or hidden behind a tap. See §3.

---

## 2. Findings

Severity scale: **critical** (blocks or misleads with money), **major** (slows a daily task or fails accessibility), **minor**, **polish**.

### Hierarchy, header and table

**F2. Header is crushed by five icon buttons.** Critical.
- Seen: `tables/_header.html.erb` puts scan, sound, Mukando, Bills and Settings as `.ibtn` 44×44 in `.icons`. `application.css:558` sets `.top .icons{flex-wrap:nowrap;flex:none}`, and its own comment says "three 44px buttons", so the layout was designed for three. That leaves the left column about 120 px. "Demo family's table" wraps over 3 lines in Kalam; `.onhand` "$166.50 in / envelopes" breaks between "in" and "envelopes"; `.sub` ("$170 in the piggy · $24 lost to cash exchange this month") runs to 6 lines. "Arrange" and "Shopping list" pills then stack, and the second one is offset 8 px by `.arrange-btn + .shop-pill{margin-left:8px}` even after it wraps (`t-top-light-390.png`). With a 7-figure total, the number takes the full column and "in envelopes" drops further (`long-names-light-390.png`).
- Why it hurts: the first screen is spent on chrome. The user scrolls past about 800 px of header and checklist before seeing a single envelope. The sound toggle, Mukando and Bills sit at the same level as the scan button.
- Fix:
  - Row 1: household name on the left (switcher), with one avatar/menu button on the right that holds Settings, Sound, Bills, Mukando and Shopping.
  - Row 2: the total, full width, `font-size:clamp(2.75rem,14vw,4.5rem)`, with "in envelopes" as a label above it, not after it.
  - Row 3: piggy and exchange-cost as two small stat chips.
  - Keep Scan as a dock action (see F1). Move Arrange into the table section header as a text button ("Edit"), and Shopping list into the menu or the Groceries envelope (where `grocery_lists/_envelope_entry` already links it).

**F7. Too many stacked notices above the envelopes.** Major.
- Seen: `tables/show.html.erb` can render, in order: switcher, pocket bar, demo banner, flash, header, bills strip, receipt inbox, tour card, install card, AI notice, privacy notice, loan requests, mukando notices, insight, IOUs, and only then `.tbl`. In the demo they are the bills strip, the Learn-the-table card (6 rows, about 520 px), the privacy notice and the IOU. The first envelope starts at y≈1200 px of a 844 px viewport (`table-light.png`, `t-top-light-390.png`).
- Why it hurts: the table, which is the product, is below the fold on every visit until the user dismisses things.
- Fix:
  - Allow at most one notice above the table, as a single dismissible "inbox" row: "3 things need you →" opens a sheet listing them.
  - Collapse the checklist to a single progress row ("Learn the table · 3 of 6 · Next: Scan a receipt") that expands on tap.
  - Render IOUs inside the envelope cards they affect (a small "owes Airtime $9" line) plus one summary chip, not as full-width rows.

**F8. The money on each card is in a handwriting font, small and tilted.** Major.
- Seen: `.tag .label` and `.bal` use `--hand` (Kalam) at `clamp(.9rem,3.8vw,1.05rem)`. The tag is rotated -1.2deg and the card is tilted by `--tilt` (`tables/_envelope_card.html.erb:6`). "$89.50 inside" is set smaller than the caption below the card ("$95.50 of $120 spent").
- Why it hurts: the user wants to know how much is left to spend, but the card's largest text is the envelope name, and the balance is the hardest number to read. "Left to spend this month" (budget − spent) is shown only in the envelope sheet (`envelopes/show.html.erb:9`), never on the card. A card shows "$89.50 inside" next to "$95.50 of $120 spent", and the user has to work out that $24.50 of budget is left. Note that balance and budget remaining are different numbers, which is itself confusing.
- Fix:
  - Card hierarchy: name (16 px, 600), then the hero figure = balance in tabular figures at 28–32 px/800, then a single bar of budget used, then a caption "$24.50 left of $120 budget".
  - When balance and budget-left differ, put the caption in the warn colour.
  - No rotation and no handwriting.

**F9. "Over budget" relies on a red rubber stamp and red bar colour.** Minor.
- Seen: `.overstamp` (rotated 14°, 0.72rem, `--stamp` red) plus `.meter.over i{background:var(--stamp)}` and `.lover` in the caption. The meter has no text alternative (`aria-hidden` on `.lbar`).
- Fix:
  - Keep the text in the caption ("$12 over"), with an icon in addition to colour.
  - Put state into the card's `aria-label`: "Groceries, $89.50 inside, $95.50 of $120 spent, over budget".

**F10. Card `aria-label` hides the budget.** Major (accessibility).
- Seen: `_envelope_card.html.erb:6` `aria-label="Open Groceries envelope, $89.50 inside"`. The aria-label replaces the whole link content, so screen-reader users never hear the caption (spent of budget, goal %, "promised to bills", over budget).
- Fix: drop `aria-label` and let the link's visible text be its name. Mark the decorative art `aria-hidden` (the `.env` already is decorative) and keep `.cap` and `.promised` readable. Or build the label from all of the facts.

**F11. Table styles.** Minor.
- Seen:
  - Scattered tilts cards by random degrees (`snapshot.tilt`), which makes the grid read as messy and is not something to keep once the look is flat.
  - List (`application.css:695-712`) is the only style where the amount sits on the right in large type. It is the closest to the new direction.
  - Groups uses `<details>`, which is good, but the empty state ("No groups yet…") sits above the cards.
  - `.addenv` "New envelope" is a dashed card the same size as an envelope. It is the most visible tile in the grid when the user has an odd number of envelopes.
- Fix:
  - Keep only three styles: **Grid** (cards), **List** (rows) and **Groups** (rows or cards in sections, with a toggle).
  - Make "New envelope" a text button in the section header, not a card.

**F12. Piggy card copy and affordance.** Minor.
- Seen: `tables/_piggy.html.erb`. The last line "Tap to feed the pig" (`.pigslot p:last-child`, handwriting, `--warn` colour) is the only call to action, and tapping opens the piggy page, not the feed form. The piggy page (`piggy-light-390.png`) shows Feed it / Take out / Goal / Lend / Loans but no history of what went in.
- Fix:
  - Card: "Piggy · $130 saved · 43% of Emergency fund $400", with a ring or bar, and a small "+ Feed" button that opens the move sheet with the piggy preselected as the target.
  - Piggy page: add the entries list as the envelope page has it.

**F13. Stamps take a third of the home screen and give no action.** Minor.
- Seen: `tables/_stamps.html.erb` renders all 10 stamps on every visit: 3 earned and 7 greyed at 35% opacity, about 1,000 px tall at 390 px (`table-light.png`). They are `<li>`s with no link, so tapping does nothing and there is no explanation of how to earn the greyed ones.
- Fix:
  - Move stamps to a "Progress" page reached from one row on the table ("3 of 10 stamps · Next: Receipt keeper").
  - Each stamp is a button opening a small sheet: how to earn it, and the date earned.

### Daily actions and tap counts

**F1. Recording a spend takes too many taps and is not in the dock.** Critical.
- Seen:
  - From `/`: tap the card (sheet opens with a 330 px envelope illustration and flap animation, `sheet-env-light-390.png`), tap Spend (the sheet is replaced), type the amount, optionally a note, then tap "Pay $X". That is 3 taps plus typing for the default envelope.
  - To record from a different envelope, the user must first find it on the table (scroll past header, notices and checklist), or change the "Whose cash did you actually hand over?" select, which only changes the *cash* source, not the budget.
  - The dock (`tables/_dock.html.erb`) has Cash in / Coach / Activity. Cash in happens a few times a month; spends happen several times a day.
- Fix:
  - Dock: [Activity] [**Spend** (primary, centre, larger)] [Cash in] [More]. Move the Coach to More or to the header.
  - The Spend sheet opens on an amount-first layout: a large amount display, a custom numeric keypad (or `inputmode="decimal"` input focused at once), and a horizontal scroller of envelope chips sorted by most recently used, with the last one selected. The note is optional and goes below. The submit label is "Pay $12 from Groceries".
  - That makes the spend 2 taps plus digits.
  - Long-press (or a secondary chip) on an envelope card can open Spend preselected. A plain tap still opens the envelope.

**F14. "Whose cash did you actually hand over?" is confusing.** Major.
- Seen: `spends/new.html.erb:9`. A select defaulting to the same envelope, labelled "Whose cash did you actually hand over?". When changed, a note says "Airtime will lend Groceries $X. Move it back when you get change." (spend_controller.js:21).
- Why it hurts: it is the second field after amount and reads as required. It is a rare edge case (paid with cash from another envelope, which creates an IOU) placed at the same weight as the amount.
- Fix:
  - Hide it behind a text button under the envelope chips: "Paid with cash from another envelope?".
  - When used, show the IOU consequence as a visual (two envelope chips with an arrow and the amount) above the Pay button.

**F15. Envelope sheet spends 330 px on an illustration before the actions.** Major.
- Seen: `envelopes/show.html.erb:2` renders `.stage-env` with the open envelope animation. The actions sit below the fold on a 667 px phone; on 844 px they start at y≈790 (`sheet-env-light-390.png`, 2× scale).
- Fix: sheet header = name + big balance + "left this month" line + bar. Then a row of four icon+label actions (Spend, Move, Count, Edit), then history. No illustration (see §3 for a flat replacement).

**F16. Allowance is only reachable from a sentence link inside the spend form.** Minor.
- Seen: `spends/new.html.erb:3` "Paying someone their allowance? Pay allowance". It is not in the envelope's actions (`envelopes/show.html.erb:22-28`).
- Fix: when `household.allowances?`, add "Allowance" to the envelope action row (or under More) and remove the inline link from the spend form.

**F17. Count everything is reached only from Settings.** Minor.
- Seen: `count_everything-light-390` back link reads "← Settings" (`countall-light-390.png`). There is no entry from the table, though counting all envelopes is part of the weekly money loop.
- Fix: put "Count all envelopes" in the table section's overflow menu and in the month summary. The back link should return to wherever the user came from.

### Forms

**F3. Count form shows "Counted and correct" before anything is typed, and alongside the adjustment buttons.** Critical.
- Seen: `cash_counts/_form.html.erb:25` `<button … class="btn pri full" data-count-target="matchButton" hidden>`. `count_controller.js` toggles `hidden`, but `application.css:303` `.btn{display:inline-flex}` beats the UA `[hidden]{display:none}`.
- Result:
  - Empty field: "Counted and correct" visible (`sheet-count-light-390.png`, `countall-light-390.png`).
  - Typed 80 against $89.50: "$9.50 less than the app says", the reasons, **and** "Counted and correct" as the primary button above "Accept as an adjustment" (`count-diff-light-390.png`).
- Why it hurts: the most prominent button tells the user the count is correct when it is not. It does submit the form, and `Ledger::ReconcileCount` will record an adjustment, but the label lies.
- Fix:
  - Add `[hidden]{display:none!important}` to the base CSS. This also protects every other `hidden` `.btn`.
  - Also show the submit's label from the state: "Matches: mark counted" or "Record $9.50 less".

**F4. Errors in sheet forms: a 9,999 move gave no visible response.** Major. Needs a developer to confirm the cause.
- Seen: in the sheet, Move cash out of Groceries (holds $89.50), amount 9999, tap "Move it". After 2 s the sheet still showed the form with no error and no spinner (`move-sheet-err-light-390.png`). The same on the full-page form (`move-err-light-390.png`). `Ledger::MoveCash#validate!` is a no-op (`app/services/ledger/move_cash.rb:30`), so moves are allowed to overdraw. The user gets no warning that Groceries will go to -$9,909.50 (unlike Spend, whose controller warns about it).
- Fix:
  - Add a live preview to Move like Spend's: "Groceries holds $89.50. This leaves it at -$9,909.50", in warn colour, with the submit label "Move $9,999 to Transport".
  - Confirm on the server whether over-moves should be allowed at all. If allowed, require a second tap.
  - Make every sheet form show the busy state (`form[aria-busy=true] button.btn::after` exists at `application.css:442`) and a toast on success or an inline error on failure.

**F5. Money inputs lose the currency once you type, and are styled three ways.** Major.
- Seen:
  - `money_input` (`application_helper.rb:52`) puts the currency only in the placeholder ("$0"). Typed values show as "120" (`spend-typed-light-390.png`) and "9999" (`move-sheet-err-light-390.png`).
  - Cash-in uses `money_input` with `class:"inp"`, which drops `.money`, so it renders at 1rem regular, while Spend renders at 1.5rem/800 (`cashin-light-390.png` vs `sheet-spend-light-390.png`).
  - Cash-in split rows use plain `text_field_tag` with placeholder "0" and right alignment.
  - The envelope form's "Monthly budget" is a plain `text_field_tag` (`envelopes/_form.html.erb:8`) while "Target" uses `money_input`, so two money fields on one form look different (`newenv-light-390.png`).
- Fix: one `MoneyField` component:
  - The currency symbol is a fixed prefix inside the field (a `<span aria-hidden>` before the input; the label carries the currency for screen readers).
  - `inputmode="decimal"`, `enterkeyhint="done"`, `autocomplete="off"`, and grouping separators formatted on blur.
  - A large size for primary amounts and a compact size for split rows, but the same prefix and font in both.

**F18. Validation timing and disabled buttons.** Minor.
- Seen:
  - Spend's Pay button is `disabled` until amount > 0 (spend_controller.js:17), shown at 45% opacity with no reason (`sheet-spend-light-390.png`, "Pay $0").
  - Cash-in's "Stuff the envelopes" is disabled from the start (`cash_ins/new.html.erb:57`).
  - Move/Settle/Forgive rely on `required`, so the browser bubble is the only error.
- Fix:
  - Keep Pay enabled. On submit with no amount, focus the amount and show an inline message "Enter how much you paid".
  - For cash-in, show the remaining-to-split line ("$46 still to put in an envelope") next to the button and keep it enabled.

**F19. Smaller form issues.** Minor.
- Envelope form, `envelopes/_form.html.erb`:
  - The icon is a free-text field (`maxlength:8`), so users must open the emoji keyboard. Offer a grid of 24 suggested icons, with "Other" for typing.
  - The legends "Savings goal (optional)" and "Paper colour" render in a different size and indent from the other labels (`newenv-light-390.png`), because `legend.f` doesn't get `label.f` margins in `.bare`.
  - Colour swatches have `aria-label: "Colour #C9A26B"`, so screen readers read hex codes. Use names ("Kraft", "Mustard", "Sage"…).
  - The "By (optional)" date input shows the US `mm/dd/yyyy` while the app writes dates as "12 Dec". Set `lang` on the input or use a month picker, since goals are monthly.
- Move: "What for?" has no placeholder and is unlabelled as optional. Mark it "Note (optional)" everywhere; Allowance already does.
- Cash in:
  - "Payday plan", "Fill to budget" and "Rest to piggy" are three equal buttons below six inputs (`cashin-light-390.png`). Put them as chips above the split rows: they are how most people will fill the form.
  - The labels "Sent electronically" and "Cash in hand" need a one-line explanation of what the exchange cost is.
- Activity filters (`entries/index.html.erb`): the empty `<input type="month">` renders as "--------- ----" in Chrome (`entries-light-390.png`). Use a select of the last 12 months ("December 2026").

**F21. Settle/Forgive copy is long and technical.** Minor.
- Seen: `write_offs/new.html.erb:3`: "Forgiving it moves no cash: the notes were already spent out of Airtime & data, so the loss stays there. This only records that the debt is let go." Settle is titled "Square up" while the table button says "Settle".
- Fix:
  - Use one verb pair everywhere: "Pay back" and "Forgive".
  - Forgive copy: "Groceries won't pay back the $9. No cash moves."
  - Show both envelopes as chips with the before → after balances.

### Activity, entry page

**F22. Activity rows: an icon on every row, ambiguous moves, no grouping.** Major.
- Seen: `entries/_entry.html.erb`:
  - Each row has an edit (pencil) and an undo (↺) icon button, two 44 px targets beside each amount. That is 30+ identical "Edit"/"Undo" buttons on the page (`aria-label="Edit"` / `"Undo"` without the entry name).
  - Moves show "$20" in ink colour with no sign or arrow ("School to Piggy bank $20").
  - There are no date headers, so "12 Dec", "11 Dec"… repeat in every sub-line.
  - Titles truncate: "Groceries at Bon Ma…", "Groceries to Transp…" (`entries-light-390.png`, `sheet-env-light-390.png`).
- Fix:
  - Rows group under sticky day headers ("Today", "Yesterday", "Mon 8 Dec") with the day's net.
  - Row = icon, title (two lines allowed), envelope and who, amount. Spends are "−$18" in ink, not red; red is reserved for over budget. Cash-ins are "+$96" in accent. Moves are "$20" with a ⇄ glyph and "School → Piggy".
  - Edit and undo move into the entry sheet. A swipe-left on the row reveals Undo.
  - Name the buttons: `aria-label="Undo Mealie meal 10kg, $18"`.

**F23. Entry page is a single list row and an upload box.** Minor.
- Seen: `entries/show.html.erb` repeats the same `_entry` row plus "Add a receipt" (`entry-light-390.png`). There is no large amount, time, budget envelope versus cash envelope, or IOU created. The back link says "Back to the table" even when opened from Activity.
- Fix: a receipt-style layout:
  - Big signed amount, title, then a definition list: When (date and time), Envelope, Paid with, Recorded by, Note.
  - The receipt thumbnail at full width.
  - Actions at the bottom: Edit, Undo (destructive, confirmed).
  - Back returns to the referrer.

### Sheet, navigation and wayfinding

**F24. Bottom sheet accessibility and behaviour.** Major.
- Seen: `layouts/application.html.erb:33-37` and `sheet_controller.js`:
  - The panel has `role="dialog" aria-label="Sheet"`, so every sheet announces as "Sheet" instead of its h2.
  - There is no focus trap. The welcome tour has one (`welcome_controller.js:113-118`), so the pattern exists.
  - Focus is not returned to the card that opened the sheet.
  - The `.grab` handle suggests drag-to-dismiss, which is not implemented.
  - Opening Spend from the envelope sheet replaces the content with no back step: the user can't return to the envelope except by closing and re-opening it.
- Fix:
  - Set `aria-labelledby` to the sheet's h2 id (the `sheet` helper can emit `id="sheet-title"`).
  - Trap Tab and return focus on close.
  - Implement drag-down to close (pointer events on `.grab` and the panel header; close past 30% of height or at velocity > 0.5 px/ms).
  - Keep a small stack in the sheet controller so nested sheets show "‹ Groceries" in place of the close button.

**F25. Direct URLs to sheet forms render as bare full pages.** Minor.
- Seen: `/envelopes/1/spends/new` opened directly (from a notification, the welcome tour or a reload) renders the form on the table background with "← Back to the table" and an empty lower half (`sheet-spend-light-390.png`, `sheet-move-light-390.png`).
- Fix: render the table underneath with the sheet open (`?sheet=` param + the existing `autoload` controller), so the context is the same however the form was reached.

**F26. Coach page contradicts itself.** Major (copy).
- Seen: `coach-light-390.png` shows "AI is on for this household. Turned on by Demo." directly above "The coach isn't switched on yet. Everything else on the table works without it." It still offers four suggested questions and an Ask button.
- Fix:
  - If the coach is unavailable, show one state: "The coach is off" with a reason and who can turn it on, and disable the input with that reason as its description.
  - Don't show suggestions that can't be answered.

**F27. Summary and Recap overlap.** Minor.
- Seen: `month_summaries/show` (table of Budget/Spent/Left, commitments, cash-in stats) and `recaps/show` (Money, Where it went, Stamps, share card) cover the same month with different numbers and layouts. Both have "← Previous" but no "Next", and the current month has no label saying it is in progress (`summary-light-390.png`, `recap-light-390.png`). The only link to Summary is a handwriting text link at the bottom of the table.
- Fix:
  - Merge them into one "Month" page with a segmented control [Month | Year], a month stepper ‹ December 2026 › with "so far" on the current month, and a Share button that opens the card.
  - Link it from the header total ("$166.50 in envelopes ›") and from the dock's More.

**F28. Welcome tour and checklist overlap.** Minor.
- Seen: `t-welcome-light-390.png`: the welcome dialog opens over a checklist that already says "3 of 6 done", with "Put cash in" and "Record a spend" struck through. Step 1 says "Welcome to your table". In the checklist, struck-through rows keep their full height (about 70 px each), so done items take as much space as open ones.
- Fix:
  - Skip the welcome when `tour.done_count > 0`.
  - Collapse done rows to a single line ("✓ 3 done").
  - The checklist's current step uses the primary button; the others are plain rows, not "Go" links (`tour-go`, about 28 px tall).

### Touch targets, contrast, focus

**F29. Targets under 44 px.** Minor.
- Seen:
  - `.iou .forgive` and `.iou .settle` have min-height 40 px. Forgive is an underlined text link with 4 px padding.
  - `.chip` is min-height 40 px.
  - `.insight button` (dismiss ×) is 40×40.
  - The checklist's "Go" links are text-sized.
  - Colour swatches are 28 px circles.
- Fix: 44 px minimum on all of them. For the swatches, make the label a 44 px hit area around a 28 px visual.

**F30. Focus ring is gold on a cream table.** Minor.
- Seen: `:focus-visible{outline:3px solid var(--gold)}` with `--gold:#E8B93A` on `--table:#EEE4D3` is about 1.5:1, below the 3:1 non-text contrast minimum. `.inp:focus-visible{outline:none}` relies on a 22%-alpha accent box-shadow.
- Fix: in the new system, a 2 px ring in the accent colour plus a 2 px offset in the background colour (a double ring), tested at ≥3:1 against both themes.

**F31. Pale text on cards.** Polish.
- Seen: unearned stamps use `opacity:.35` on a greyscale emoji, so they are barely visible. `.tour li.done` is struck through in ink-soft.
- Fix: unearned stamps as outlined shapes at full-contrast ink-soft, not low opacity.

### Text overflow

**F32. Long names and big amounts.** Major.
- Seen in `long-names-light-390.png`, with a 48-character name and $1,234,567.89:
  - The card label clamps to 2 lines with an ellipsis ("Children's school fees and…"). The balance fits only because the tag is wide.
  - The caption "$1,095.50 of $120,000 spent" wraps to 2 lines and pushes "$485 of this is promised to bills" to 2 more, so cards in the same row get uneven heights.
  - The header total "$12,345,678.90" fills the column and "in / envelopes" breaks.
  - The IOU row wraps the debtor name over 3 lines with Forgive/Settle squeezed to the right.
  - Spend's h2 "Spend from 🛒 Groceries" will wrap for long names; `text-wrap:balance` helps.
- Fix:
  - Cards get a fixed structure: name max 2 lines, amount on a single line with `font-size:clamp()` that steps down for 9+ characters (`.amount[data-len="long"]`), caption max 2 lines.
  - Compact large amounts on the card ("$1.23M") with the full value in the sheet and the accessible label.
  - IOU becomes a stacked layout: text on top, actions below, at widths under 360 px.

### Dark mode

See §2a below, filled in from the dark screenshots.

### Desktop

**F20. No desktop layout.** Major.
- Seen: `.wrap{max-width:560px}`, `.panel{max-width:560px}`, `.dock .in{max-width:528px}`. See §2b below for the 1280 px screenshots.
- Fix: see §3 "Desktop".

### Delight that currently misfires

**F33. Feedback after a spend is decorative only.** Minor.
- Seen: `fx.js` comment: "every action also has a toast". `flyBill` animates a bill from the source envelope to the target (or off-screen). The toast is a generic dark pill at the bottom for 3.2 s. Nothing on the affected card changes visibly except the re-rendered number, with no count-up.
- Fix: see §4. The changed card should do the work: the number ticks down and the bar animates.

---

## 2a. Dark mode findings

(see below)

## 2b. Desktop findings (1280 px)

(see below)

---

## 3. Redesign proposals under the new direction

The current metaphor is cash in envelopes on the kitchen table. Keep the *idea* (named containers of real cash, one shared table) and drop the props: no wood, kraft, tape, wax seal, handwriting, tilt or perforated stamps. The new language is a geometric **container** shape: a rounded rectangle with a single notch or flap line cut into the top edge. That notch is the one nod to "envelope". It also echoes the wordmark if the wordmark uses a geometric notch or counter.

### Tokens this area needs (names for the design system to fill)
- Colour:
  - `--bg` warm off-white (≈ #F6F1E9) and near-black (≈ #111010) for dark mode.
  - `--surface` one step off the background.
  - `--ink` near-black, and off-white in dark mode.
  - `--ink-2` at about 62% for secondary text, kept at 4.5:1 or better.
  - `--accent` (user-chosen; default a saturated warm red-orange or electric green), with `--on-accent` computed for contrast.
  - Semantic `--over` (over budget), `--low`, `--ok`.
  - Every envelope colour is a **tint of the accent or a fixed set of 8 flat hues**, used only for the card's top strip or notch, never as a full-card fill. Full-colour cards make the accent meaningless.
- Type: one geometric sans for everything.
  - Amounts use tabular figures with tight tracking (-0.03em).
  - Sizes: hero total 56–72 px/800; card amount 28–32 px/800; sheet amount 48 px/800; body 16 px/450; labels 13 px/600 in uppercase with +0.04em tracking, used sparingly.
- Shape: radius 20 px (cards), 14 px (buttons and inputs), 999 px (chips). 1.5 px hairlines at 12% ink. No drop shadows on cards, only one elevation shadow on the sheet and the dock.
- Grid: 4 px base; 16 px phone gutters, 24 px tablet, 32 px desktop.

### The table (home)
- **Phone (390 px), top to bottom:**
  1. App bar, 56 px: household name (tap = switcher sheet), right side one avatar button (menu: Settings, Sound, Bills, Shopping, Mukando, Pocket).
  2. **Hero**: label "IN ENVELOPES", then the total at 64 px. Below it, two stat chips in a row: "Piggy $130" and "Spent this month $159.50 of $285". The hero is tappable and opens the Month page.
  3. One "needs you" row when anything is pending (IOUs, bills due, loan requests, receipts to check, notices): "3 things need you" with a count badge. It opens a sheet listing them. The checklist shows here as a compact progress row until done.
  4. Section header "Envelopes" with a right-aligned text button "Edit" (arrange) and an overflow menu (Count all, New envelope, Table style).
  5. Envelopes in the chosen style.
  6. Piggy card (full width).
  7. Single row: "Stamps 3/10 · Next: Receipt keeper ›".
  8. Spacer for the dock.
- **Grid style card** (2 columns on phone, about 171 × 150 px):
  - Top strip in the envelope hue, 6 px, with the notch.
  - Icon (a 20 px glyph from a curated set, or the emoji in a 32 px tinted circle).
  - Name, 15 px/600, up to 2 lines.
  - **Balance**, 28 px/800, tabular.
  - Bar (6 px, radius 3) showing budget spent. Its fill is ink, `--low` past 80% and `--over` past 100%.
  - Caption, 13 px ink-2: "$24.50 left of $120", or "$12 over" in `--over` with a ▲ glyph.
  - Badges in the top-right corner, at most one: goal ring (16 px), "IOU" dot, or "Promised $485" pin.
  - States:
    - Empty (balance 0): balance in ink-2, with the caption "Empty · tap to fill".
    - Negative: balance in `--over` with the caption "Short $X · Count it".
- **List style row** (64 px): icon, name, caption on line 2, balance right-aligned at 20 px/800, bar under the full row (3 px). This is the best default for households with more than 8 envelopes.
- **Groups**: section headers are 13 px uppercase labels with the group total right-aligned and a chevron. Grid or list inside.
- **Interactions:** tap = open envelope sheet. Long-press (500 ms, with haptic) = quick action menu: Spend, Move, Count. On desktop, hovering a card reveals a "Spend" button on the card.

### Envelope sheet
- Header: icon + name (20 px/700), close button. Below it the balance at 48 px, the line "$24.50 left to spend this month", and the bar. A goal shows as a second bar with its own label.
- Action row: four equal buttons, 64 px tall, icon above label. Spend (filled accent), Move, Count, More (Edit, Allowance, Shopping list, Archive).
- History: grouped by day, as in Activity.
- Desktop: the sheet becomes the right-hand detail panel (see below).

### The spend sheet (the most important screen)
- Amount display at 56 px centred, with the currency as a lighter prefix. A custom keypad (3×4, 64 px keys, with "." and ⌫) on phones. It avoids the OS keyboard covering half the sheet and allows a "00" key. On desktop, a focused real input with `inputmode="decimal"`.
- "From" row: horizontally scrolling chips of envelopes (icon + name + balance in 12 px). The last-used envelope is first, and the envelope the sheet was opened from is selected.
- "Note (optional)" single line, collapsed under "Add note · Add receipt" text buttons.
- "Paid with other cash?" text button (see F14).
- Primary button full width, 56 px: "Pay $12 from Groceries". It is disabled-looking only when the amount is 0, and tapping it then explains why.

### Piggy
- A flat geometric pig is fine and can stay as the one character in the system, but drawn in 3–4 flat shapes (body circle, snout ellipse, ear triangle, coin slot rect) in ink on the accent, not pink with gold coins.
- The fill level is a clean horizontal mask that rises with goal %.
- Card: pig glyph at 56 px on the left; on the right "Piggy", the amount at 28 px, "43% of Emergency fund · $230 to go", and a "+ Feed" pill button.

### Stamps
- Rename them "Badges", or keep "Stamps" but draw them as flat geometric medallions: circle, squircle, hexagon and so on, one per family of achievement. Each has a 24 px line icon. When earned they are a solid accent fill; when not, a 1.5 px ink-2 outline.
- No perforations, tilt or gold seal.
- Grid of 4 per row on phone on a dedicated Progress page.

### Dock
- Phone: a floating bar 64 px tall, 16 px from the bottom and sides, radius 20, surface colour with one shadow.
- Five slots: Table (home), Activity, **Spend** (centre; a 56 px circle in accent that rises 8 px above the bar), Cash in, More (Coach, Month, Scan, Count all).
- Labels are 11 px under 24 px icons. The active tab has the label in ink and a 4 px dot above the icon.
- Scan a receipt is a secondary action inside the Spend sheet ("Scan instead") and in More, not a header icon.
- Desktop: the dock becomes a 240 px left rail with the same items as rows, and Spend as a full-width accent button at the top.

### Bottom sheet
- Radius 24 top corners, surface colour, a 36×4 grabber that works, a 56 px header with the title at left and close at right.
- Max height 92%. Content scrolls under a sticky footer that holds the primary button.
- On tablet and desktop (≥ 900 px), sheets become a right-side panel 420 px wide, not modal, so the table stays usable beside it. Forms that need focus (cash in) can use a centred 560 px dialog.

### Desktop (≥ 1024 px)
- Three regions:
  1. Left rail, 240 px: wordmark, household switcher, nav (Table, Activity, Month, Coach, Bills, Shopping), Spend and Cash in buttons, user menu at the bottom.
  2. Main, fluid, max 960 px: hero row with total + 3 stat tiles in one line; then envelopes in a 3–4 column grid (`repeat(auto-fill,minmax(220px,1fr))`) or a list with columns (Name, Budget, Spent, Left, Balance, bar). The piggy tile sits in the grid as a double-width tile.
  3. Right panel, 400 px: the selected envelope (history and actions) or the open form. With nothing selected, it shows Recent activity (last 8 entries).
- Keyboard:
  - `S` spend, `C` cash in, `M` move (from the selected envelope), `/` search activity.
  - Arrow keys move selection across cards; Enter opens; Esc closes the panel.
  - Show these in tooltips.
- Tablet (600–1023 px): no rail, dock at the bottom; grid of 3; sheets as a right-hand panel in landscape.

### Activity, entry, month
- Activity: sticky filter bar (chips: All, Spends, In, Moves; envelope and person as dropdown chips; month stepper), day-grouped rows as in F22. Desktop: a table with columns, plus the right panel for the entry.
- Entry: a receipt card (see F23).
- Month: one page (see F27). It opens on a big "Spent $159.50 of $285" with a segmented bar per envelope (each segment in its hue), then the per-envelope table, then the share card.

### Coach
- A chat surface with the same sheet header. Suggestion chips are a horizontal scroller above the input.
- Proposals are cards with a mini preview of the change: the envelope chips with before → after balances, plus Confirm and Dismiss.

### Welcome tour and checklist
- The tour spotlight stays, as a flat 4 px accent ring around the target with a 60% `--bg` scrim, a 280 px card with title, body, step dots and Next.
- Skip it if any checklist step is done.
- Checklist: a compact progress row on the table, expanding to a sheet with the six steps. Each step is a row with a 24 px circle (number or check) and the action as a button on the current step only.

## 4. Delight: micro-interactions, motion and sound

Motion principles for this area:
- Durations: 120 ms for presses, 200–280 ms for state changes, 320–420 ms for sheets and number counts. Nothing over 600 ms except confetti on rare milestones.
- One standard easing: `--ease-out: cubic-bezier(.2,.8,.2,1)` for entering and changing. One spring-like easing: `--ease-snap: cubic-bezier(.3,1.4,.5,1)` for small overshoots on success. `--ease-in: cubic-bezier(.4,0,1,1)` for exits.
- Only `transform`, `opacity`, `clip-path` and colour change. Never `height` or `top`.
- Reduced motion (`prefers-reduced-motion: reduce`): opacity crossfades of 120 ms or less and instant number changes. Sounds still play if on, since they are not motion. Haptics stay unless `navigator.vibrate` is absent.
- Sound is off by default for new users (today it defaults to on). It is turned on in the menu, plays a 1-note preview when enabled, and the master gain is set to −18 dBFS. All sounds are under 250 ms and share one sonic palette: sine and triangle with a soft attack (5 ms), short decay and a little high-pass, so they feel "designed", not "cartoon".
- Haptics: `navigator.vibrate` exists on Android Chrome only. iOS Safari ignores it, which is fine.

| # | Trigger | Motion (what, how long, easing, properties) | Sound (Web Audio recipe) | Haptic | Reduced motion |
|---|---|---|---|---|---|
| D1 | Press any button, card, chip or key | Scale to 0.97, 90 ms `--ease-out`; release back in 140 ms `--ease-snap` | Keypad keys only: "tick". 1 ms noise burst through a bandpass at 4 kHz Q 2, gain 0.05, plus sine 1,800 Hz for 25 ms, gain 0.03 | Keypad: `vibrate(6)` | No scale; background tint change only |
| D2 | Keypad digit entered | Amount display: new digit slides up 8 px and fades in, 140 ms `--ease-out`. The whole number re-centres with `transform` (FLIP), not by layout | D1 tick | `vibrate(6)` | Instant |
| D3 | Delete (⌫) | Last digit slides down 8 px and fades out, 120 ms `--ease-in` | Sine 900 Hz for 30 ms, gain 0.03 | none | Instant |
| D4 | Invalid amount (submit with 0, or a non-numeric paste) | Amount display shakes on X: 0, −6, 5, −3, 0 px over 260 ms, linear | "Nope": two square waves at 220 Hz then 196 Hz, 50 ms each, gain 0.04, lowpass 1.2 kHz | `vibrate([20,40,20])` | No shake; the error text appears and the field border turns `--over` |
| D5 | Sheet open | Panel translateY 100% → 0 in 320 ms `--ease-out`; scrim opacity 0 → 1 in 200 ms. The source card scales to 0.98 and back (180 ms) as a hint of origin | Soft "whoosh up": filtered noise 120 ms, bandpass sweeping 600 → 1,800 Hz, gain 0.04 | none | Fade 120 ms |
| D6 | Sheet close (button, Esc, scrim or drag) | translateY to 100% in 220 ms `--ease-in`. On drag, it follows the finger 1:1 and snaps back with `--ease-snap` if released under 30% | none | none | Fade 120 ms |
| D7 | **Spend recorded** (the daily moment) | (1) Pay button: the label crossfades to ✓, 160 ms. (2) The sheet closes (D6). (3) On the table the card for that envelope pulses (scale 1 → 1.03 → 1, 260 ms `--ease-snap`). Its balance **counts down** from old to new over 420 ms `--ease-out` with tabular figures, so it does not jitter. Its bar animates width via `transform: scaleX` in 420 ms. (4) A toast slides up 16 px: "−$12 Groceries · Undo", visible 5 s. | "Spend": a two-note *descending* minor third, sine. E6 (1,318 Hz) for 70 ms, then C♯6 (1,108 Hz) at +60 ms for 120 ms. Gain 0.06; attack 4 ms, exponential decay. Feels like "out" | `vibrate(12)` | No pulse or count; the number changes, the toast fades in |
| D8 | Spend that puts an envelope over budget | As D7, then the bar's fill crossfades to `--over` at 420 ms, and a 6 px `--over` dot pops on the card (scale 0 → 1, 200 ms `--ease-snap`) | D7, then one low triangle at 330 Hz for 90 ms at +200 ms, gain 0.04: informative, not punishing | `vibrate([12,60,24])` | Colour change only |
| D9 | **Cash in stuffed** | Each card that received money pulses in sequence: 60 ms stagger in table order, scale 1 → 1.04 → 1, 280 ms, its balance counting up (360 ms). Hero total counts up last (480 ms) | "Cash in": an ascending major arpeggio, C6–E6–G6 (1,047/1,319/1,568 Hz), sine plus a little triangle, 50 ms apart, 90 ms each, gain 0.05; a final soft "shimmer" of high-passed noise at 8 kHz, 120 ms, gain 0.02 | `vibrate([10,30,10,30,18])` | Numbers update; one 120 ms fade highlight on the hero |
| D10 | **Move cash** | A 12 px accent dot travels from the source card to the target card along a gentle arc: 380 ms `--ease-out`, `offset-path` or a WAAPI translate with 2 keyframes plus a midpoint 40 px up. Source counts down and target counts up, both finishing as the dot lands. Replaces `flyBill`'s rotating banknote | "Pass": sine glide 900 → 1,350 Hz over 140 ms, gain 0.04 | `vibrate(10)` on land | No dot; both numbers change |
| D11 | Feed the piggy | D10's dot drops into the pig's slot; the pig's fill mask rises by the new % (300 ms `--ease-out`); the pig squashes (scaleY 0.94 → 1, 220 ms `--ease-snap`) | "Coin in": sine 2,093 Hz for 40 ms, then 2,637 Hz at +35 ms for 160 ms, gain 0.05, with a 3 ms click of noise at the start. A much shorter cousin of today's `coin()` | `vibrate(14)` | Fill changes instantly |
| D12 | Goal milestone (25/50/75/100%) | 25/50/75: the goal ring draws to its new value (500 ms `--ease-out`) and a small "50%" label pops above the card (scale 0.8 → 1, 220 ms) for 1.6 s. **100%**: geometric confetti of 24 particles (squares, circles and triangles in accent and ink, gravity, 900 ms total, from the card, not the screen centre) | 25–75: D9's arpeggio, two notes only. 100%: four-note arpeggio C6–E6–G6–C7 plus a 300 ms sustained C7 with a slow 200 ms release, gain 0.06 | 100%: `vibrate([20,40,20,40,60])` | The ring value changes; a toast announces "Goal reached" |
| D13 | Count matches | Count field border turns `--ok`; a ✓ draws (stroke-dashoffset 24 → 0, 240 ms) inside the field's right edge | "Match": two simultaneous sines at 1,568 Hz and 1,976 Hz (a major third) for 160 ms, gain 0.04 | `vibrate(10)` | The ✓ appears |
| D14 | Count differs | The diff line slides in 6 px from the top (200 ms); no shake. The amount is in `--low` or `--over` | none (not an error) | none | Instant |
| D15 | Undo (toast or swipe) | The row collapses (scaleY to 0 with opacity, 200 ms, then removed); the affected card counts back (360 ms) | Reverse of D7: C♯6 then E6, gain 0.04 | `vibrate(8)` | Instant |
| D16 | Settle an IOU | The IOU chip on both cards "unlinks": a 2-segment line between the chips separates (each half translates 8 px outward and fades, 260 ms); both balances count | "Unclip": noise click at 3 kHz for 8 ms, then sine 1,175 Hz for 90 ms | `vibrate(10)` | Chip fades out |
| D17 | Stamp or badge earned | The badge flies to the centre at scale 0.6 → 1.1 → 1 (480 ms `--ease-snap`) over a 40% scrim, holds 1.2 s, then shrinks to the "Stamps" row (360 ms). Tap to dismiss early | "Badge": triangle C5 (523 Hz) and G5 (784 Hz) together for 80 ms, then sine C6 at +90 ms for 260 ms, gain 0.06 | `vibrate([16,50,30])` | A static dialog that the user dismisses |
| D18 | Pull to refresh or live update from another member | The changed card's top strip flashes the accent (opacity 0 → 1 → 0, 600 ms); the number counts. A small avatar of who changed it appears on the card for 3 s | none (another person's action should not make noise on your phone) | none | Strip only |
| D19 | Envelope reorder (Arrange) | The lifted item scales 1.03 with an elevation shadow; the others slide with FLIP in 180 ms `--ease-out`; drop at 140 ms `--ease-snap` | Pick: sine 700 Hz for 20 ms. Drop: sine 520 Hz for 30 ms. Gain 0.03 | Pick: `vibrate(8)`; drop: `vibrate(6)` | No scale; instant reorder |
| D20 | Welcome tour step | Spotlight ring morphs between targets (translate and size via FLIP, 320 ms `--ease-out`); card crossfades text in 160 ms | none | none | Jump |
| D21 | Sound toggled on | The speaker icon bars draw in, 200 ms | A single D7 first note, so the user hears the level | none | — |

### Keep, change or remove in `app/javascript/lib/fx.js`
- `toast()`: **keep and change.** Add an optional action button (Undo), a 5 s duration for actions with undo, `aria-live="polite"` on one shared region (`role="status"` on new nodes can be missed by screen readers), and a slide-up 16 px + fade in 200 ms. Stack at most 1. A new toast replaces the old one.
- `flyBill()`: **replace** with D10's accent dot. The rotating banknote (`rotate(340deg)`, `scale(1.15)`, an 80 px rise) is skeuomorphic and slow (800 ms). Keep the useful parts: the `rectOf` lookup and the fallback when the source is off-screen. Retarget it to `[data-env]` on the new cards.
- `wobble()` and the `pig-wobble` keyframes (rotate ±6°, 600 ms): **change** to D11's squash, 220 ms.
- `dropCoins()`: **remove** (5 coins spinning `rotateY(720deg)` over 700 ms + 110 ms stagger is about 1.2 s). D11 covers it.
- `confetti()`: **keep the canvas engine, change the particles.** Flat geometric shapes in accent and ink, not green bills and gold coins. Lower the gravity, 24–40 particles, and emit from the card's rect instead of `innerHeight * .35`. Use it only for D12 (100%) and D17. Today it runs on routine flows, so it loses its meaning.
- `runEffects()`: **keep** (server-chosen effects are a good pattern). Add kinds `count` (animate a number in a target), `pulse` (card) and `haptic`. Map the new sound names.

### Keep, change or remove in `app/javascript/controllers/sound_controller.js`
- Engine (`ac()`, `tone()`, `noise()`): **keep.**
  - Add a single master `GainNode` at −18 dBFS and a gentle `DynamicsCompressor`. Today each tone connects straight to `destination`, so stacked sounds clip.
  - Add an optional `BiquadFilter` high-pass at 150 Hz.
  - Use `setTargetAtTime` for releases to avoid clicks.
- `coin`: **change** into D11 (shorter, softer: gain 0.14 → 0.05).
- `coins`: **remove** (random pitches sound like a slot machine).
- `paper` and `flap`: **remove** (they are paper props).
- `chaching`: **remove.** Its square wave at 1,320 Hz is the harshest sound in the set. Replace it with D9.
- `oink`: **remove** from routine flows. If the pig stays the mascot, keep one designed "oink" as an easter egg (tap the pig 5 times).
- `thud`: **remove** (110 → 60 Hz at gain 0.25 is the loudest sound in the set, and it has no clear meaning).
- `fanfare`: **change** into D12's 100% and D17. Use it only for goals and badges.
- `tick`: **keep**, retuned to D1 (gain 0.03 is right; use sine, not square).
- Default `enabled`: today it reads the meta tag and treats anything other than "false" as on. **Change** the default to off for new users, with the master toggle in the menu (F2).
