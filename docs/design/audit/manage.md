# Dura UI/UX audit: everything outside the home table

Scope: auth (sign in, sign up, magic link, password reset, Visa), consent and agreement, households (create, join, switch), members and invitations, Settings, account and devices, account closure, funding sources, bills and occurrences, reminders, calendar feed, expected income, loans, debt planner, shopping, goals, mukando, guides, developers, legal and the public error pages.

Source: `/home/kuda/work/dura-wt-baseline` (frozen main). Screenshots are in `/tmp/claude-1000/-home-kuda/81a46ca9-1df7-4250-b172-5e9ea034910b/scratchpad/audit/manage/` (390 px phone unless the name ends in `-1280`). Stitched crops are in `audit/manage/crops/`.

Notes on method:
- The baseline server on :3047 went down part-way through the audit (connection refused from about 12:12). I did not restart it. Signed-in desktop (1280 px) shots of in-app screens were therefore not captured: the `*-light-1280.png` files for settings, bills, debt, account, mukando, shop-list and loan-show are the sign-in page (rate-limited) and should be ignored. The desktop critique below is based on the CSS (`.wrap{max-width:560px}`, application.css:56) and on the public pages that were captured at 1280 px (`guides-light-1280.png`, `home-light-1280.png` = landing).
- I could not create a mukando group, so the group, cycle, record, share-out and keeper screens are reviewed from code only. The mukando index, start-a-group and dead-invite screens were captured.
- Demo data I created and left in the demo household: bills "Rent", "ZESA electricity" and "School fees (Term 1, …)", debts "Edgars account" and "Aunt Rudo", one personal piggy loan "Phone repair" ($40), and a shopping list "Month-end shop" with 5 items. My screenshot runs also added about 12 browser sessions to the demo user (visible in `account-light.png`).
- A red "Bullet Warnings" badge from the N+1 gem appears bottom-left on many dev screenshots. It is dev-only and is not counted as a finding.

---

## 1. Summary: the five changes that would help this area most

1. **Give every feature a home: a real navigation model.** Today, Bills and Mukando are two unlabelled icons in the table header. Shopping is a pill. Loans are reachable only from the Piggy sheet (`piggies/show.html.erb:25`). The debt planner is reachable only from a Settings button and the Loans page. Expected income is reachable only from a small text link on Bills and on Month summary. Guides are not linked from inside the app at all. Every secondary page's back link says "Back to the table", whatever page you came from. Replace this with a 4-tab bottom bar on phone and a left rail on desktop, with "Plan" and "Money" hubs (section 4).
2. **Break Settings up.** The page is 4,949 px tall on a phone (about 6 screens). It has about 30 full-width outlined buttons of equal weight, three separate "Save" buttons, and feature launchers (Count everything, Scan a receipt, Month summary, Paying off debt, Mukando) mixed in with real settings. Settings should become a grouped list of rows that open focused sub-pages. The new Appearance section goes near the top (section 3).
3. **Finish the screens that were never designed.** The password reset pages are raw Rails scaffold: no layout card, no labels, inline `style="color:red"`, `<br>` line breaks (`passwords/new.html.erb`, `passwords/edit.html.erb`; `pw-new-light.png`). The 404, 422 and 500 pages are stock Rails pages in system font and red, and tell users to "check the logs" (`public/404.html`; `e404-light.png`). A bad household invitation link raises `RecordNotFound` (`invite-bad-light.png`), while a bad mukando link gets a designed "This invite has gone" page (`mk-join-bad-light.png`). These are the first screens a locked-out or lost user sees.
4. **Make money actions safe and legible.** "Pay Rent" lets you pay $450 from a Groceries envelope holding $89.50 with no warning (`bill-pay-light.png`). A bill whose first due date is next month disappears from the Bills list right after you add it (`bills2-light.png` has no "School fees"; it exists at `/bills/3`, `bill3-light.png`). Shopping "Remove", funding "Archive" and device "Sign out" act on one tap with no undo. The "Delete household" button is live before the name is typed. Add envelope-cover warnings, a horizon ("Next 30 days") on Bills, and undo toasts for reversible deletes.
5. **One component system for forms, rows and actions**, built on the new tokens. Today the same ideas are drawn several ways:
   - Amounts: currency inside the placeholder (`bills/_form.html.erb:9`) versus a prefix affix (`loans/new.html.erb:17`).
   - Checkboxes: native 13 px boxes (`settings/show.html.erb:103,109`, `accounts/show.html.erb:9`) versus 24 px `.tick` versus hidden-input chips.
   - Button groups: `.acts` grids that leave orphans ("New plan" alone on a row in `loan-show-light.png`, "Archive" half-width in `debt-show-light.png`).
   - Section titles: handwriting `.sec` titles defined three times (application.css:880, 911, 1032).

   One `Field`, `MoneyField`, `Toggle`, `Row` and `ActionBar` component set fixes most of the findings below at once.

---

## 2. Findings

Severity scale: **critical** (blocks or misleads with money or access), **major** (real friction or confusion for most users), **minor**, **polish**.

### 2.1 Information architecture and navigation

**IA-1. Features have no consistent entry point (critical)**
- **What I saw.** In the home header (`tables/_header.html.erb:21-28`), five 44 px icon buttons sit side by side: scan, sound, a `users-three` icon (Mukando), a `bank` icon (Bills) and a gear. Only screen readers get names (`aria-label`). On screen, a "people" icon means savings groups and a "bank" icon means bills. Shopping is a pill (`.shop-pill`, line 19). The dock (`tables/_dock.html.erb`) has Cash in, Coach and Activity only. Here is how each feature is reached:
  - Loans: only via the Piggy sheet (`piggies/show.html.erb:25`).
  - Debt planner: Settings → Cash → "Paying off debt" (`settings/show.html.erb:61`), or the small link on Loans (`loans/index.html.erb:7`).
  - Expected income: `bills/index.html.erb:7` and `month_summaries/show.html.erb:37` only.
  - Funding sources, Members, Account and Join: Settings only.
  - Guides: no in-app link at all.

  Screenshots: `crops/home-light-0.png`, `settings-light.png`.
- **Why it hurts.** People can't use features they can't find. The sound toggle is a top-level control while Loans is three levels deep. A user who wants to "plan for next month" has no single place to go.
- **Fix.** Adopt the navigation in section 4:
  - Phone: bottom tabs Table · Plan · Money · You, with a centre "+" for Cash in and spend actions.
  - Desktop: a left rail with the same items.
  - Move Bills, Expected income, Shopping, Goals and Debt into a "Plan" hub. Move Loans, Funding sources, Count everything, Month summary and Mukando into "Money".
  - Take the sound toggle out of the header; it moves to Settings → Appearance.
  - Give every icon button a visible label at ≥ 600 px, and a tooltip and long-press label on phone.

**IA-2. Back links ignore where you came from (major)**
- **What I saw.** `sheet()` defaults `back:` to `["Back to the table", root_path]` (`app/helpers/application_helper.rb:9`). Any sheet opened as a full page therefore says "Back to the table". Examples: Pay a bill opened from the bill page (`bill-pay-light.png`), Repay and Forgive opened from the loan page (`loan-repay-light.png`, `loan-forgive-light.png`), Match (`bill-match-dark.png`), and the shopping list itself (`shop-list-light.png`, which also has a separate "All lists" link in the title row). Bills and Loans index both say "Back to the table" too.
- **Why it hurts.** Tapping back drops you two levels up and loses your place. This happens most after a full-page reload or when following a notification deep link (bill reminders push to `/bills/:id/occurrences/:id/pay`).
- **Fix.**
  - Pass an explicit parent to every `sheet(back:)` call: pay, skip and match go back to the bill, repay, reschedule and forgive go back to the loan, and a debt payment goes back to the debt.
  - Give the shopping list "Shopping lists" as its back link and drop "All lists".
  - Under the new nav, top-level hubs have no back link at all. The tab bar is the way out.

**IA-3. The household switcher is a bare `<select>` that navigates on change, and you can't create a second household (major)**
- **What I saw.**
  - `shared/_household_switcher.html.erb` renders `<select data-action="switcher#go">`, and only when you belong to more than one household.
  - There is no "New household" anywhere for a signed-in member. `new_household_path` is linked only from the mukando index (`mukando/groups/index.html.erb:32`) and as the "Not now" fallback in joins.
  - Settings → People mixes "Join another household", "Explore with sample data" (which creates a household) and a dashed "Private" button that opens the private pocket.
- **Why it hurts.**
  - A select that changes page on change fails WCAG 3.2.2 for keyboard users: arrowing through options fires navigation.
  - The label "Private" on a button doesn't say what it opens.
  - Households, join, demo and pocket are one concept, and they are spread over three places.
- **Fix.**
  - Make the household name in the page header a button that opens a "Tables" sheet. List each household with a check on the current one, then the Private pocket (lock icon), then "New household", "Join with a code" and "Try a sample household".
  - Remove these items from Settings → People.

**IA-4. Feature launchers live in Settings (major)**
- **What I saw.** Settings → "Cash" (`settings/show.html.erb:55-62`) holds Count everything, Scan a receipt, Funding sources, Month summary and Paying off debt. Settings → "People" holds Mukando. None of these are settings.
- **Why it hurts.** People go to Settings to change things, not to do things. It also makes Settings longer.
- **Fix.** Move them to the Money and Plan hubs (section 4). Settings keeps only configuration.

**IA-5. Bills only shows the current budget month, so new bills vanish (critical)**
- **What I saw.**
  - `bills/index.html.erb:21` groups only `@month.overdue/due_soon/later/paid/skipped`. I added "School fees …" due on 3 Jan (20 days out). The page redirected back to `/bills`, and the bill does not appear (`bills2-light.png`). It exists at `/bills/3` (`bill3-light.png`).
  - The empty-state copy "No bills yet" would also show if every bill fell next month.
- **Why it hurts.** A user who has just added a bill thinks it failed and adds it again, which creates a duplicate commitment.
- **Fix.**
  - Add a "Next month" group (or show the next 35 days), plus an "All bills" list that shows each bill once with its next due date.
  - After create, redirect to the bill and show a toast: "School fees added. First due 3 Jan."

**IA-6. Guides and Developers ignore that you're signed in (minor)**
- **What I saw.** `landing/_nav.html.erb:16-19` always shows "Sign in" and "Get Dura". A signed-in user who opens a guide sees "Sign in" and no way back to their table. In `guides-light-1280.png` the guide grid fills only about 60% of the width, and the right third is empty.
- **Fix.**
  - When `authenticated?`, replace the CTA with "Open your table →".
  - Add "Help & guides" to Settings → About and to the desktop rail footer.
  - On desktop, let the guide grid use three columns up to 1200 px.

### 2.2 Settings (`settings/show.html.erb`, 200 lines; `settings-light.png`, `crops/settings-0..3.png`)

**SET-1. Length and button flood (critical for IA, major for usability)**
- **What I saw.** 14 cards in one column, 4,949 px tall on a 390 px phone. About 30 full-width `.btn` elements, mostly the same outlined style:
  - "Save settings" (line 20), "+ New envelope", "Arrange envelopes and groups".
  - 5 launcher buttons, 6 people buttons.
  - "Turn off weekly email", "Save reminders", "Turn on notifications on this device", "Turn off notifications on this device", "Send me a test".
  - "Put amounts in", "Make a new link", "Stop the feed", "Turn off Dura news", "Show me around again", "Your agreement".
  - Export CSV and Export JSON, "Close my account", "Delete Demo family", "Sign out".

  Weight cues are inconsistent. Dashed `.ghost` borders are used both for "turn off" toggles (line 90, 150) and for destructive actions (line 134, 184).
- **Why it hurts.**
  - No scannable structure, so finding one control means scrolling past six screens.
  - Dashed means both "secondary" and "danger".
  - "Sign out" is the last thing on the page and looks like any other button.
- **Fix.** Rebuild as described in section 3: a grouped list of 56 px rows (icon, label, current value, chevron or switch), where each heavy card becomes its own page. Use one primary action per sub-page.

**SET-2. On/off settings are buttons whose label is the opposite of the state (major)**
- **What I saw.** Weekly email: the text reads "On." and the button reads "Turn off weekly email" (lines 85-90). Dura news works the same way (lines 145-150). On the calendar feed, "Put amounts in" / "Take amounts out" is a button that posts (line 131).
- **Why it hurts.** Users have to read a sentence to learn the state. The button flips the page and moves focus to the top after a full reload.
- **Fix.**
  - Use `role="switch"` toggles with a visible "On"/"Off" state. Each one autosubmits through the existing `autosubmit` controller, like the table style picker already does (`settings/_table_style.html.erb:6`).
  - Show an inline "Saved" tick (the `.note.saved` pattern at `_table_style.html.erb:21`) instead of a page reload.

**SET-3. Push notification buttons show both states at once (major)**
- **What I saw.** "Turn on notifications on this device" and "Turn off notifications on this device" both render, always (lines 114-115, `crops/settings-2.png`). `push_controller.js` never checks `pushManager.getSubscription()` on `connect()`. It only disables the enable button after a successful subscribe.
- **Fix.**
  - On `connect()`, read `Notification.permission` and `getSubscription()`. Show one switch labelled "Notifications on this phone", in the state that matches.
  - If unsupported, show a disabled switch with "Install Dura to your home screen to get notifications".
  - If denied, show "Blocked in your browser settings" with a help link.

**SET-4. Three separate Save buttons, and the household form is disabled for members with no explanation (minor)**
- **What I saw.**
  - Household fields are `disabled: !current_membership.owner?` (lines 13-19) with no note saying why.
  - "Save settings" is the same green primary as "Save reminders".
  - Currency symbol is a free text box (maxlength 4). Time zone is a 150-item select.
- **Fix.**
  - In a Household page, show read-only rows for members with "Only Demo (owner) can change these".
  - Make currency a picker: USD $, ZAR R, ZWG, BWP P, Other.
  - Default the time zone from the browser (`Intl.DateTimeFormat().resolvedOptions().timeZone`) with a "Use my phone's zone" link.

**SET-5. The "Delete household" button is live before the name is typed (major)**
- **What I saw.** In the danger zone (lines 187-196), the "Delete Demo family" button is enabled with an empty field. The server rejects a mismatch (`households_controller.rb:46`), but only after a confirm dialog and a round trip. The text field has no visible label, only `aria-label`.
- **Fix.**
  - Visible label: "Type Demo family to confirm".
  - Keep the submit disabled until the value matches, using the existing `consent` controller pattern. Drop the extra `turbo_confirm`.
  - Move the whole thing to Household → "Delete household…", its own page.

**SET-6. Copy rows truncate the secret URL (minor)**
- **What I saw.** The calendar feed URL is cut at "http://127.0.0.1:3047/calendar/fee…" (`crops/settings-2.png`). Copy is an outlined button beside it. The copy controller gives no visible success state in the static shot.
- **Fix.**
  - Show a masked summary ("dura.app/calendar/…a8f3") with a filled Copy button.
  - On copy, the button turns into "Copied ✓" for 1.6 s (see section 5).
  - Add "Add to Google Calendar" and "Add to Apple Calendar" deep links (`webcal://` and Google's `cid=` URL), so most people never handle the URL.

### 2.3 Auth, consent and onboarding

**AUTH-1. Password reset is unstyled scaffold (critical)**
- **What I saw.** `passwords/new.html.erb` and `edit.html.erb`: bare `<h1>`, `tag.div(flash[:alert], style: "color:red")`, inputs without `.inp` or labels (placeholder only), `<br>`, and a native grey submit button (`pw-new-light.png`). Focus ring sits flush to the left edge.
- **Why it hurts.** Locked-out users are the most anxious users. The page looks broken and phishy, and it has no labels for screen readers.
- **Fix.**
  - Use the `.wrap.auth` card like sign-in, with a label "Email" (`autocomplete="username"`), a primary "Email me a reset link" button, and a "Back to sign in" link.
  - On submit, show a success state: "If an account uses that address, a link is on its way. It works for 15 minutes."
  - Edit page: one "New password" field (`autocomplete="new-password"`, minlength 8) with a show/hide toggle and a live "8+ characters" hint. Drop the confirmation field if show/hide is present.

**AUTH-2. Sign-up and sign-in details (minor)**
- **What I saw.**
  - Sign-up (`registrations/new.html.erb`): password has `minlength: 8` but no visible hint. Errors come back as one sentence at the top (`form_error … to_sentence`), not per field.
  - Sign-in: the magic-link alternative is hidden in a `<details>` card with a native ▶ marker (`signin-light.png`). The `.auth` card is full-bleed at 390 px (no side margin, since `.wrap.auth` puts padding inside the card) and has a skeuomorphic tape strip.
  - Neither page has a show-password toggle.
- **Fix.**
  - Inline per-field errors (`aria-describedby`, red text under the field, `aria-invalid`) and the hint "At least 8 characters".
  - Add a show-password eye button (44 px).
  - Make "Email me a sign-in link" a secondary text button that swaps the form in place.
  - Give the auth card 16 px side margins on phone.
  - Under the new brand, use the wordmark at 40 px instead of the Kalam `.brand` (application.css:343).

**AUTH-3. Visa screens use the same heading for both cases (minor)**
- **What I saw.** `visa_auth/confirm.html.erb` and `welcome.html.erb` both show the h1 "Sign in to Dura with your Muchiround Visa", with "Link my account" and "Not now" as stacked full-width buttons of near-equal weight.
- **Fix.**
  - Headings: "Link your Visa to this Dura account" (confirm) and "Make your Dura account with Visa" (welcome).
  - Make "Not now" a text button under the primary.
  - Show both identities side by side (Visa avatar and email ↔ Dura email) so it is clear what is being linked.

**AUTH-4. Consent screen (minor)**
- **What I saw.** `consents/show.html.erb` puts the required and optional (AI) consent on one card, with a disabled primary until the first box is ticked and a ghost "decline" button. This is good legal design. On the agreement page, though, the "In your households" paragraph is rendered at about 16 px while the surrounding notes are 13-14 px (`agreement-light.png`, `crops/dark-montage.png` 4th column). The type scale is inconsistent.
- **Fix.**
  - Normalise to body-sm.
  - In the new design, show a step indicator for the new-user path ("1 Account · 2 Agreement · 3 Your table") so consent reads as a step, not a wall.

**AUTH-5. Onboarding ("Lay out your envelopes", `households/new.html.erb`) (minor)**
- **What I saw.**
  - The copy is hard-coded: "cash in your Payoneer or FNB money" (line 9). The goal amount placeholder is "Goal $" (line 27) before any currency has been chosen.
  - Currency, month start and time zone are not asked here. The user has to find them later in Settings.
  - The secondary card has three or four stacked equal buttons: "Play with a sample month", "I have a join code", "Back to my table", "My savings groups".
- **Fix.**
  - Add a compact "Money" row: currency chips plus "Month starts on the 1st (change)". Prefill the time zone from the browser.
  - Say "cash in your mobile money or bank transfer".
  - Make the alternatives text links under the primary: "Have a join code? · Try a sample month".

### 2.4 Members, account, devices, closure

**ACC-1. Devices list shows raw user-agent strings (major)**
- **What I saw.** "Mozilla/5.0 (X11; Linux x86_64) AppleWebKi…" repeated about 12 times, each row with a red "Sign out" (`account-light.png`; `accounts/show.html.erb:19`). There is no "Sign out everywhere else" option, and the IP is shown raw.
- **Fix.**
  - Parse the user agent into "Chrome on Android", "Safari on iPhone" or "Dura app (installed)", with a device icon. Show "Active now / last seen 3 days ago" instead of the IP. The IP can go in an expandable row.
  - Add one "Sign out of all other devices" button at the bottom with a confirm.
  - Make the row "Sign out" a neutral text button: it is not destructive to data.

**ACC-2. Sound preference lives in three places (minor)**
- **What I saw.** A header toggle (`tables/_header.html.erb:23`), an account checkbox "Sounds on" (`accounts/show.html.erb:9`, native 13 px box), and `<meta name="sound-enabled">`.
- **Fix.** One "Sound" switch in Settings → Appearance (with a volume preview). Remove the header button and the account checkbox.

**ACC-3. Members page (minor)**
- **What I saw.** A sole owner sees "Leave" (red) next to themself (`memberships-light.png`). The invite card is titled "Invite your partner", which assumes a couple. Join code is a separate card with only a button. Pending invitations appear as a small sentence: "Waiting: a@b (links last 7 days)".
- **Fix.**
  - Hide "Leave" for a sole owner and explain: "You're the only owner. Make someone else owner first, or delete the household."
  - Title the card "Invite someone".
  - Combine invite email and join code under one "Add a person" sheet with two tabs: Email invite and 6-character code. The code is shown big and mono, with a Share button (Web Share API).
  - List pending invites as rows with "Resend" and "Cancel".

**ACC-4. Account closure is clear (good), but the final action is visually weak (polish)**
- **What I saw.** In `close-light.png`, the numbered steps 1-2-3 are excellent. The final "Close my account" is a dashed ghost button.
- **Fix.** Once the box is ticked, make the final action a solid danger button (white on danger red) so the commitment is unambiguous. Keep it disabled until then. Make the whole tick row the hit area.

**ACC-5. Funding sources is an inline-edit grid that wraps badly (major)**
- **What I saw.** Each source is a text input with a "Save" button that wraps under it, and a red "Archive" floats at mid-height (`funding-light.png`; `funding_sources/index.html.erb:14-17`). Only `aria-label="Name"` on each input. There's no explanation of what a funding source is used for beyond one line, and Archive has no confirm or undo.
- **Fix.**
  - Show a plain list of rows (name and "used 4 times this month"). Tapping a row opens an edit sheet with Rename and Archive.
  - Use a single "+ Add a source" row at the end.
  - After Archive, show an undo toast for 6 s.

### 2.5 Bills, occurrences, income

**BILL-1. Paying more than the envelope holds isn't warned (critical)**
- **What I saw.** "Pay Rent: $450 still due. It comes out of 🛒 Groceries, which holds $89.50." "Pay it" is fully enabled with 450 prefilled (`bill-pay-light.png`, `bill_occurrences/pay.html.erb`).
- **Why it hurts.** Either the envelope goes negative silently, or the server rejects it after the tap. Either way the user learns too late.
- **Fix.**
  - Run a live check (a Stimulus controller like `loan-form` already does for the piggy): when amount > envelope cash, show an inline warning under the field: "Groceries only has $89.50. Pay $89.50 now, or move money in first."
  - Offer a secondary "Move money into Groceries" sheet link.
  - Keep the submit enabled only if overdraw is allowed by the ledger rules.

**BILL-2. Bill identity borrows the envelope's emoji (minor)**
- **What I saw.** `bills/show.html.erb:5` puts `@bill.envelope.emoji` in the h1, so "Rent" shows a 🛒 shopping cart (`bill-show-light.png`).
- **Fix.** Use a bill glyph (calendar or receipt icon, in the accent colour) for the bill. Show the envelope as a chip in the subtitle: "Every month · paid from [🛒 Groceries]".

**BILL-3. Occurrence card actions are scattered (minor)**
- **What I saw.** In `bills/_occurrence.html.erb` (manage mode): "Pay" pill at top right, "Skip" and "Match a spend" as underlined text links, then "Change this one" on a separate line about 30 px lower (`bill-show-light.png`). Text links are about 20 px tall. The long name wraps over three lines (`bill3-light.png`).
- **Fix.**
  - Card layout: name and status pill, then due date, amount and envelope on one meta line, and an ActionBar row with Pay (primary, filled), and Skip, Match and Edit as 44 px secondary chip buttons.
  - Long names clamp to two lines with the full name in the page title.

**BILL-4. Bills header and totals (minor)**
- **What I saw.** The handwriting "Overdue" title is followed by a tiny count "1" that reads as a stray mark (`bills2-light.png`). The totals card sits above the list and pushes it down. The "Income you're expecting" link is 12 px text above the totals.
- **Fix.**
  - Show the count as a pill ("Overdue · 1") in the UI font.
  - Make the totals a three-stat strip: Due this month $485, Paid $0, Still due $485, with a progress bar.
  - Turn Income and Bills into a segmented control at the top of the Plan hub ("Bills | Income"), so the link isn't needed.

**BILL-5. Match a spend uses native radios (minor)**
- **What I saw.** 13 px default radio buttons, white in dark mode (`bill-match-dark.png`). The list isn't filtered to the bill's envelope.
- **Fix.**
  - Use full-row selectable cards (56 px, check icon on select). Show the bill's envelope first with "Other envelopes" collapsed.
  - Label the optional amount "Use only part of it (optional)" with the full amount as a placeholder.

**BILL-6. Bill name silently truncated (polish)**
- **What I saw.** "School fees (Term 1, Chiedza and Tafadzwa at Mabelreign Girls High)" was saved as "…Mabelreign Girl" because `maxlength` cut the input as I typed, with no counter (`bill3-light.png`).
- **Fix.** Show a counter from 80% of the limit ("52/60"), and put details in the Note field placeholder.

### 2.6 Loans and debt

**LOAN-1. Loan actions orphan and overflow (minor)**
- **What I saw.** On `loans/show.html.erb`, the `.acts` grid gives Repay (primary), Skip a month, and then "New plan" alone on a second row (`loan-show-light.png`). Forgive appears only for forgivers (line 63), but `/loans/1/forgiveness/new` renders the full form for the borrower too (`loan-forgive-light.png`). The submit would then fail.
- **Fix.**
  - Show one primary (Repay) full width, and a row of secondary buttons (Skip · Reschedule · Forgive) that wraps evenly with `grid-template-columns:repeat(auto-fit,minmax(120px,1fr))`.
  - In `Loans::ForgivenessesController#new`, redirect a borrower back to the loan with a notice.

**LOAN-2. The loan page puts the contract first and progress second (minor)**
- **What I saw.** The "The agreement" card (6 rows of terms) comes first. The progress tiles (Paid $0 · Left $40 · Next due 1 Jan 2027) and the actions come second.
- **Fix.**
  - Lead with a progress hero: big "$40 left", a progress ring or bar, "Next $20 on 1 Jan", and the Repay button.
  - Fold "The agreement" into a collapsible "Terms" section.
  - Show History as a timeline with dots.

**DEBT-1. Debt plan controls are inconsistent (major)**
- **What I saw.** In `debt_plans/_plan.html.erb`:
  - "Which goes first?" renders in a different, lighter font and indent than other labels (`debt2-light.png`).
  - The two strategy options are stacked pill chips of different widths.
  - The extra-payment range slider has a tiny 14 px thumb beside a money field.
  - Debt names in "The order" are underlined links in heading weight.
- **Fix.**
  - Use a two-segment control ("Avalanche: highest interest" | "Snowball: smallest balance"), full width, 44 px.
  - Pair the slider with ± steppers and give the thumb 28 px. The money field updates live and the headline date animates (section 5).
  - Make order rows tappable cards with a chevron, not underlined text.

**DEBT-2. Debt empty state says it twice (minor)**
- **What I saw.** A card reading "No debts in the plan yet" in handwriting, followed immediately by a second heading "Nothing owed?" with the CTA (`debt-light.png`).
- **Fix.** One empty state: an illustration (a flat geometric "0" with a tick), "No debts on the plan", one sentence, and "Add a debt".

**DEBT-3. Debt detail action grid (minor)**
- **What I saw.** In `debt-show-light.png`: "Log a payment" full width, then "Correct the balance" (wraps to two lines), "Edit details", "Mark paid off" and "Archive" in an uneven 2×2 with Archive half-width.
- **Fix.**
  - Primary: "Log a payment".
  - Secondary row: "Edit" (which opens a sheet with name, rate and minimum, plus "Correct balance" inside it).
  - Put "Mark paid off" and "Archive" in an overflow (⋯) menu.

### 2.7 Shopping

**SHOP-1. The add form dominates and each item is a big card (major)**
- **What I saw.** The "Add something" card (name, how many, aisle, price estimate, button) is about 370 px tall and sits above the list. Each item is its own card about 118 px tall with "I'll get this", Edit and Remove (`shop-list-light.png`). Five items fill two screens.
- **Why it hurts.** In the shop you need a dense checklist you can tick with a thumb, not forms.
- **Fix.**
  - Make the list a single grouped table per aisle, with 56 px rows: tick circle (44 px hit area), name and quantity, a "Kuda" or "Me" claim chip, and a ⋯ menu for Edit and Remove. Swipe left to remove (with undo), swipe right to claim.
  - The add form becomes a sticky bottom input ("Add an item…", like a chat composer). Quantity, aisle and estimate sit behind a "Details" chevron.
  - Ticked items collapse into a "Got (3)" section.

**SHOP-2. The index has an empty card around the button (polish)**
- **What I saw.** "New list" sits alone inside a big card. The list row has both an "Open" pill and a tappable row (`shopping2-light.png`).
- **Fix.** Make the row the link (chevron) and remove "Open". "New list" becomes a full-width dashed "+" row or the hub's top-right action.

### 2.8 Mukando

**MK-1. Group page is one long column of 8+ cards, with secondary navigation at the bottom (major, from code)**
- **What I saw.** `mukando/groups/show.html.erb` stacks these cards: Record (keeper), Waiting for you, Disputed, share-out ready, This month, My position, Loans, Where the money is, Rules, Members, The book, and a "More" nav card at the bottom with Loans, Share-out, keeper hand-over and "My records & leaving" (lines 138-142).
- **Fix.**
  - Give the group page a header (name, keeper, pay-in day) and a segmented tab bar: Overview · Book · Members · Money. "Waiting for you" stays pinned at the top of Overview as an attention banner with a count.
  - On desktop, show Overview on the left and the Book on the right.

**MK-2. Start-a-group consent box (minor)**
- **What I saw.** `mk-new-light.png`: a 4-line bold paragraph next to a 24 px checkbox, then a disabled "Next" in desaturated green with "Tick the box above to continue." This is good legal design, but the wall of bold text reads as shouting.
- **Fix.** Use regular weight with the key phrase in bold ("only for people I invite"). Put a progress label above the form: "Step 1 of 3 · Name and rules · Payout order · Invite".

**MK-3. Mukando entry points (minor)**
- **What I saw.** Mukando has an unlabelled `users-three` icon in the home header, a button in Settings → People, and a link on onboarding.
- **Fix.** Put Mukando in the Money hub as a row with a live count ("Sisters circle · your turn in March"). Show the "Waiting for you" count as a badge on the Money tab.

### 2.9 Error, empty, loading and success states

**ERR-1. Public error pages are stock Rails (critical)**
- **What I saw.** `public/404.html`, `422.html`, `500.html`, `400.html` and `406-unsupported-browser.html` are all 135-line stock pages in red, with "If you're the application owner check the logs" (`e404-light.png`). `public/offline.html`, by contrast, is on-brand (`crops/out-montage.png` 4th column).
- **Fix.** Write self-contained HTML (no asset pipeline) on the new tokens, each with the wordmark, a one-line human cause and "Go to your table" / "Try again":
  - 404: "This page isn't on the table."
  - 422: "That form went stale. Go back and try again."
  - 500: "Something broke on our side. Your money records are safe."
  - 406: "Your browser is too old for Dura. Update it or use Chrome or Safari."

  Inline a 2 KB SVG wordmark. Support light and dark with `prefers-color-scheme`.

**ERR-2. Bad household invitation link crashes (critical)**
- **What I saw.** `/invitations/nope` raises `ActiveRecord::RecordNotFound` in `InvitationsController#show` (`invite-bad-light.png`, the dev error page). In production this falls to the stock 404.
- **Fix.** Rescue it in the controller and render a designed "This invite has gone" page, mirroring `mukando/joins/gone.html.erb` (which is already good). Include "Ask Demo for a new link, or join with a code."

**ERR-3. No visible success feedback after most actions (major)**
- **What I saw.** Success is a `.flash` bar at the top of the next page (application.css:330, ink background). On long pages like Settings it is scrolled out of view, and it doesn't announce itself (no `role="status"` in `flash_messages`).
- **Fix.**
  - Use a global toast region (`aria-live="polite"`) pinned above the bottom bar, with auto-dismiss after 4 s and Undo where possible.
  - Send flash keys `notice` and `alert` into it.
  - Keep the `effects` channel (`layouts/application.html.erb:44`) for confetti moments.

**ERR-4. Loading states (polish)**
- **What I saw.** A spinner on submitting buttons via `form[aria-busy]` (application.css:439-444). This is good. There's no skeleton state for sheets loading into `turbo_frame "sheet"`.
- **Fix.** Show a 3-line skeleton in the sheet panel while the frame is busy (`turbo-frame[busy]`), and keep the spinner rule.

### 2.10 Accessibility, touch, contrast, dark mode

**A11Y-1. Small native checkboxes and radios (major)**
- **What I saw.**
  - `label.f` with `check_box_tag` in Settings (lines 103, 109) and Account (line 9): 13 px boxes with native blue in dark mode (`crops/dark-montage.png` col 3).
  - The Match page uses native radios.
  - `.del` text buttons are 40×40 (application.css:282), under 44.
  - Shopping "Edit" and "Remove" are text about 20 px tall.
- **Fix.** Use one Toggle (switch) and one Check component at 24 px visual with a 44 px row hit area and `accent-color: var(--accent)`. Set `.del` min-size to 44.

**A11Y-2. Focus ring colour (minor)**
- **What I saw.** The global `:focus-visible` is a 3 px gold outline (application.css:55). Inputs replace it with a 22% accent glow (line 215). On the light sheet `#FCF8F0`, gold `#E8B93A` is about 1.8:1, which is under the 3:1 needed for non-text contrast.
- **Fix.** In the new system: a 2 px focus ring in `--ink` (near-black) with a 2 px offset in light, and off-white in dark, or the accent if it reaches ≥ 3:1. Inputs get a 2 px accent border plus the ring.

**A11Y-3. Icon-only header buttons and the sheet's generic name (minor)**
- **What I saw.** The sheet dialog is `aria-label="Sheet"` (`layouts/application.html.erb:37`) for every sheet.
- **Fix.** Set `aria-labelledby` to the sheet's h2 when the frame loads (in `sheet_controller.js`).

**DARK-1. Dark mode is warm brown with a pale mint primary (minor)**
- **What I saw.**
  - The primary is `#A5D9AE` on `#2B211A` with dark text (`bills2-dark.png`). It reads as a disabled or tinted button next to the light-on-dark outlined secondaries.
  - Red "Archive" and "Sign out" (`#FFA594`) on brown are fine for contrast, but they shout next to the soft palette.
  - Native controls (checkboxes, radios, date and time pickers) aren't themed (`color-scheme` is not declared).
- **Fix.**
  - Declare `color-scheme: light dark` on `:root` (and per `[data-theme]`) so native controls follow the theme.
  - In the new system, dark is near-black `#0E0E0E` with the chosen accent at full strength. Primary buttons use accent fill with an ink chosen per accent for ≥ 4.5:1.
  - Danger text is used only inside the destructive confirm, never as row actions.

### 2.11 Desktop layout

**DESK-1. Everything is a 560 px column (major)**
- **What I saw.** `.wrap{max-width:560px}` (application.css:56). At 1280 px the app is a narrow strip with about 360 px of empty table on each side. The dock is also capped at 528 px. Sheets open as phone-style bottom panels.
- **Fix.**
  - At ≥ 1024 px: a 240 px left rail (wordmark, household switcher, the nav items from section 4, then You/Settings at the bottom), and a content area with a 12-column grid, max 1200 px.
  - List and detail pages (Bills, Loans, Debt, Shopping, Mukando) become two-pane: the list on the left (380 px), the selected item on the right. The URL changes and the back link disappears.
  - Settings becomes a two-pane layout: section list on the left, the section's page on the right.
  - Sheets open as a right-side drawer of 440 px, not a bottom sheet.
  - Forms stay at a max of 560 px within the pane. Totals strips go full width.

---

## 3. Proposed structure for Settings

Settings becomes an index of grouped rows. Each row is 56 px tall: 24 px icon in a 36 px rounded square, the label (body, 600), the current value in the secondary colour, right-aligned, and a chevron. Toggle rows show a switch in place of the chevron. There are no full-width buttons on the index. On desktop, the index is the left pane and the selected page shows on the right.

Order (most used and most personal first, legal and danger last):

1. **Profile header** (not a row): avatar initial, first name, email. Tapping it opens Account.
2. **Appearance** (new, its own page; the row shows "Coral · System")
   - Theme colour: 6-8 swatches as 44 px circles, plus custom. Changes preview live on a mini table card at the top of the page.
   - Appearance: three-way segmented control Light | Dark | System.
   - Table style: the existing 4 visual tiles, from `_table_style.html.erb`, restyled flat.
   - Sound: a switch, plus a "Play a sample" button and volume (Low/Normal). This replaces the header button and the account checkbox.
   - Reduce motion: three-way Follow device | On | Off.
   - Saves on change with an inline "Saved" tick. Per user, as table style is today.
3. **Household: Demo family** (own page)
   - Name, currency (picker), month starts on (stepper 1-28), time zone. Read-only for members, with "Only the owner can change these".
   - Envelopes: a row "5 envelopes" → the envelope manager page (today's list plus New and Arrange).
   - Members: a row "1 member · Invite" → Members page.
   - Funding sources: a row "3 sources" → Funding page.
   - Email receipts address: a row → copy page.
   - At the bottom: "Leave household" (members) or "Delete household…" (owner) → confirm page.
4. **Tables**: a row "Demo family + Private pocket" → the household switcher sheet (switch, new, join, sample).
5. **Notifications** (own page)
   - Bill reminders: switch, how early (chips: On the day · 1 · 3 · 7 days), time, "Show amounts on the lock screen" switch, "Send a test".
   - This phone: a single push switch with a true state (SET-3).
   - Weekly email: switch. Dura news: switch.
6. **Calendar**: a row "On · amounts hidden" → page with Add to Google, Add to Apple, Copy link, a show-amounts switch, then "New link" and "Stop the feed" at the bottom.
7. **Privacy & AI**: a row "AI on" → today's agreement page (`consents/edit`), restyled. It contains Your AI switch, household AI lines, download a copy, and Terms/Privacy links.
8. **Account & security**: a row → name, email, change password, Visa link status, devices (ACC-1), and "Sign out of all other devices".
9. **Apps & agents**: a row "2 tokens" → API tokens page (moved out of Account).
10. **Your data**: a row → Export CSV, Export JSON, per household.
11. **Help**: Getting started tour ("Show me around again", with sticker status), Help & guides, Install Dura on this phone (only when not installed), What's new.
12. **About**: version, Terms, Privacy, Developers.
13. **Sign out**: a centred text button in ink, not a card.
14. **Close my account…**: a small danger text link at the very bottom, leading to today's closure page.

What leaves Settings entirely: Count everything, Scan a receipt, Month summary and Paying off debt (to the Money and Plan hubs), Mukando (to Money), Private pocket, Join and Sample (to the Tables switcher).

---

## 4. App-wide navigation model

### Phone (< 768 px)
Bottom tab bar, 64 px plus the safe area, 4 tabs and a centre action:

| Tab | Holds | Badge |
|---|---|---|
| **Table** | the envelopes (home), piggy, stamps, IOUs | — |
| **Plan** | segmented: Bills · Income · Shopping · Goals · Debt (horizontal scroll chips at the top; last-used remembered) | count of overdue bills |
| **+** (centre, accent fill, 56 px) | opens an action sheet: Cash in, Spend, Move, Scan a receipt, Count | — |
| **Money** | Activity (ledger), Loans, Mukando groups, Month summary/Recap, Funding sources, Count everything | mukando "waiting for you" count |
| **You** | Settings index (section 3), with the profile at the top | dot when an agreement or AI notice is pending |

- Coach stays one tap away: a floating chip on Table, and in the + sheet as "Ask the coach".
- Household switching: tap the household name in the Table header to open the Tables sheet.
- Back links appear only on pages deeper than a hub. Hubs have none.

### Desktop (≥ 1024 px)
- Left rail, 240 px: wordmark; household switcher (name and chevron); Table, Plan (expanding to Bills, Income, Shopping, Goals, Debt), Money (expanding to Activity, Loans, Mukando, Summary, Funding); then a divider and Coach. At the bottom: You/Settings, Help, and a "+ New" primary button.
- Content area with list and detail panes as described in DESK-1. Keyboard shortcuts: `N` for new, `/` for search in Activity, `G` then `B` for Bills.
- Between 768 and 1023 px: a collapsed 72 px icon rail with labels under the icons.

---

## 5. Delight: micro-interactions for this area

All durations assume `prefers-reduced-motion: no-preference` and the user's "Reduce motion" setting off. Sounds play only when the Sound switch is on, at most one per user action, ≤ 250 ms, and −18 LUFS or quieter.

| # | Trigger | What moves | Duration | Easing | Sound | Reduced-motion fallback |
|---|---|---|---|---|---|---|
| 1 | Theme swatch tapped (Appearance) | The whole UI's accent tokens cross-fade. The chosen swatch scales 1 → 1.15 → 1 and grows a 2 px ring. The preview card's primary button fills from the swatch's position (circular clip-path reveal) | 320 ms reveal, 180 ms swatch | `cubic-bezier(.2,.8,.2,1)` | soft "tick" (pitch follows hue: warm = lower) | instant token swap, ring appears with no scale |
| 2 | Light/Dark/System segment changed | The segment thumb slides. Page colours cross-fade via the View Transitions API (`document.startViewTransition`) | 240 ms thumb, 300 ms fade | `cubic-bezier(.3,0,.2,1)` | none | instant swap |
| 3 | Any settings switch toggled | The knob travels with a 2 px overshoot. The track fills with the accent from the knob side. An inline "Saved ✓" fades in to the right and out after 1.2 s | 180 ms knob, 150 ms fade | `cubic-bezier(.34,1.56,.64,1)` (overshoot) | "click-on" / "click-off" pair (on is higher) | state changes instantly, "Saved" shown statically for 2 s |
| 4 | Copy (feed URL, receipts address, join code, API token) | The button label flips to "Copied ✓" with a vertical slide (old text up and out, new text in). The icon morphs copy → check | 200 ms, revert after 1600 ms | `ease-out` | short "pip" | text swap, no slide |
| 5 | Bill paid (Pay it submitted) | The occurrence card's status pill morphs Due → Paid (width animates, colour to success). The card slides out of "Due soon" and drops into "Paid" (FLIP). The totals strip numbers count down to the new value | 260 ms pill, 380 ms FLIP, 600 ms count | `cubic-bezier(.2,.8,.2,1)` | "stamp" thunk (low, dry) | instant re-render with a toast |
| 6 | Bill overdue on load | The overdue pill gets a single 2-pulse glow (box-shadow 0 → 6 px → 0), once per session | 2 × 400 ms | `ease-in-out` | none | static red pill |
| 7 | Shopping item ticked | The tick circle fills from the centre (scale 0 → 1) and the check draws by stroke-dashoffset. The name gets a strike-through drawn left to right. After 600 ms the row collapses (height → 0) and reappears in "Got" | 160 ms fill, 220 ms draw, 280 ms collapse | `cubic-bezier(.2,.8,.2,1)` | light "tick" (the existing `sound#play` "tick") | check appears, row moves without animation |
| 8 | "I'll get this" claim | The button morphs into a chip with the user's initial avatar (width and colour tween). Other household members see it arrive via broadcast with a 120 ms fade | 220 ms | `ease-out` | none | instant |
| 9 | Swipe to remove (shopping, funding source) | The row follows the finger. Past 40% it snaps out left, the list closes the gap, and an undo toast slides up from the tab bar | snap 200 ms, gap 240 ms, toast 220 ms in, 6 s life | `cubic-bezier(.2,.8,.2,1)` | soft "whoosh" | swipe disabled; ⋯ → Remove; toast fades in |
| 10 | Debt plan: strategy or extra changed | The order list re-sorts with FLIP. The "Debt-free by" headline rolls month and year digits like an odometer (each digit translateY). "5 months sooner" counts up | 420 ms FLIP, 500 ms odometer | `cubic-bezier(.2,.8,.2,1)` | very soft "tick" per whole month gained, capped at 4 | numbers swap, list re-orders instantly |
| 11 | Loan repaid in full | The progress bar fills to 100%, then the card's "Open" pill turns to "Paid off" with a single flat confetti burst (accent and ink squares, 24 pieces, from the pill) on the existing `#confetti` canvas | 500 ms fill, 900 ms burst | fill `ease-out`, particles gravity | "cha-ching" short chord | bar set to 100% and a "Paid off" toast |
| 12 | Sheet opens (phone) | The bottom sheet rises with a spring and the backdrop fades to 40%. On desktop, the right drawer slides in 24 px plus a fade | 300 ms phone, 220 ms desktop | spring (stiffness 380, damping 34) ≈ `cubic-bezier(.2,.9,.25,1)` | none | opacity fade 120 ms |
| 13 | Tab change (bottom bar) | The active indicator (pill behind icon and label) slides between tabs. The icon swaps outline → filled. Content cross-fades with an 8 px rise | 220 ms indicator, 180 ms content | `cubic-bezier(.3,0,.2,1)` | none | instant |
| 14 | Mukando "Waiting for you" confirmed | The confirmation card flips to a "Confirmed ✓" face (rotateX 0 → 90°, swap, 90° → 0), then collapses. The Money tab badge decrements with a scale bump | 2 × 140 ms flip, 240 ms collapse | `ease-in-out` | "confirm" two-note up | card replaced by an inline "Confirmed" line |
| 15 | Sign-in success | The wordmark's heavy letterforms slide together (letter-spacing −0.02 → −0.06em) as the auth card scales out to 0.98 and fades. The table fades in | 360 ms | `cubic-bezier(.2,.8,.2,1)` | none | plain navigation |
| 16 | Form validation error | The field border turns danger, and the field does one horizontal shake (±4 px, 3 cycles). The error text slides down from 0 height. Focus moves to the first invalid field | 240 ms shake, 160 ms text | `ease-in-out` | low "nope" blip | no shake; colour, text and focus only |
| 17 | Delete-household name match | When the typed name matches, the disabled danger button fills with the danger colour from left to right like a fuse, then becomes active | 300 ms | `linear` | none | instant enable |
| 18 | Pull to refresh on hub pages (PWA) | The wordmark's dot (or accent glyph) stretches and spins once on release | follows drag; 500 ms spin | spring | soft "pop" on release | standard spinner |

Design notes for sounds: build a set of 6 (tick, click-on, click-off, pip, stamp, chord), all from one synthesized palette (e.g. marimba plus soft noise) so they feel related. Route them through the existing `sound_controller.js`, keyed by name, and preload them on the first user gesture.
