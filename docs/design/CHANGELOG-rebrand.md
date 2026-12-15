# Rebrand changelog (December 2026)

What changed for people using Dura, what the owner still has to decide, and
what was left for later on purpose. The design system itself is in
`docs/brand/BRAND.md`; the patterns are on `/styleguide`.

## What people will notice

### The look
- A new wordmark and the Geist typeface. The wooden table, kraft paper, tape,
  stamps-as-postage, tilted cards and the handwriting font are gone.
- Quiet neutral surfaces, hairline borders and soft shadows; one accent for
  the primary action, selection and focus. Seven accents to pick from
  (Jacaranda by default, Kariba, Baobab, Msasa, Flame lily, Maize, Ink) and a
  light, dark or system theme, per person, in Settings > Appearance.
- Every amount shows cents and a true minus sign: `−$18.00`, never `-$18`.
  Amount fields show two decimals when filled in for you (`1.20`).
- No emoji in the interface or in messages, and no confetti.

### Getting around
- Phone: a tab bar (Table, Plan, the raised Spend button, Money, You).
  Desktop: a left rail with the household switcher, "Record spend" (key `S`)
  and every destination.
- Plan and Money are hub pages: one row per feature with the figure that
  matters. Every feature, including Stamps, Count everything, Scan a receipt,
  Funding sources, Month summary, Paying off debt and Mukando, is at most two
  taps from the table.
- Every page has one back link to where it belongs. "Back to the table" is
  gone.
- Forms for one moment (spend, cash in, move, count, square up, pay a bill)
  open in a sheet: a bottom sheet on a phone, a drawer or a centred dialog on
  desktop.

### The table
- The cash on hand leads; Record spend, Cash in and Move sit under it.
- Three styles per person: Grid, List or Groups (Arrange).
- Everything that wants a look (bills due, receipts to check, IOUs, the
  "Learn the table" checklist, a changed privacy notice, the install prompt)
  is one list of rows; on a wide screen it sits beside the envelopes instead
  of pushing them down. A new household sees its first envelopes without
  scrolling on a 390 × 844 phone.

### Money actions
- Record a spend in one sheet: the amount first, the envelope as a row of
  options, the button names the amount ("Record $12.40"), an overdraw is
  called out before you save.
- Undo is the action on the "Recorded" toast. A toast that arrives while a
  sheet is open shows inside the sheet and can be tapped.
- Cash in in two steps with quick fills (to budget, payday plan, rest to the
  piggy) and a running "Left to place".
- Move and Count show the after-balances live; square up and forgive show
  both envelopes before and after.
- Confirmations ("Archive this bill?", "Undo this spend?") are Dura's own
  dialog, with Cancel focused and a red button for anything destructive.
- A refused form shakes the field once and says why under it.

### Sound and motion
- Sound is off for new people and turned on in Settings > Appearance, with a
  volume slider for the device. Soft plucks, one per action; a goal gets a
  short run of notes.
- Motion is short and explains what moved: sheets slide, amounts roll, cash
  flies to the envelope it landed in. "Reduce motion" (or the system setting)
  turns movement into quick fades.

### Everything else
- Settings is an index of groups with one page per group, two panes from
  1100 px wide.
- Bills, loans, debts, shopping lists, receipts and expected income share one
  detail header with a single "more" menu.
- Shopping lists, members, funding sources, activity and history use the
  same row shapes.
- A new landing page, static pages, emails for all ten mailers and social
  cards in the new brand; the guides and developer docs describe the new
  product.
- The install screenshots in the app manifest were re-shot on the new design.

## Owner decisions

Settled on 14 December 2026.

1. **Sound stays on for existing people.** New people start with sound off.
   Existing rows keep their stored `sound_enabled`, so everyone who has used
   Dura before hears the new cues on their next visit. No data migration. The
   launch email says where to turn them off.
2. **"Piggy bank", not "Savings pot".** The navigation, hubs, guides and tour
   all say "Piggy bank", matching the pot's default name and "Loans from the
   piggy".
3. **Everyone is shown around again.** `Tour::VERSION` is 2. The migration
   `RestartTourForTheRedesign` gives existing accounts `tour_version` 1 and
   clears `tour_seen_at`, so each person sees a six-step "what moved" spotlight
   once (table, record a spend, Plan, Money, You). People who had hidden an
   unfinished checklist get it back; a finished one stays put away. New
   accounts start on version 2 and get the first-time welcome. For the next
   big change, bump `Tour::VERSION` and rewrite the refresher steps in
   `tours/_welcome.html.erb`; no migration is needed.
4. **A launch email.** `AnnouncementsMailer#product_update_2026_12`, "Dura has
   a new look". Preview it at `/rails/mailers`. It sends itself: the migration
   `SendTheRedesignAnnouncement` queues `Announcements::SendJob` twenty
   minutes after the production deploy, once per person. Set
   `ANNOUNCEMENTS_REPLY_TO` in the deploy environment so replies reach a
   person; without it they go to `MAILER_FROM`. The rake task
   `announcements:product_update_2026_12` still exists and skips anyone the
   job already reached.
5. **The granary picture on the landing page is AI generated.** Its caption
   and alt text describe a dura without calling the image a photograph or
   placing it anywhere.
6. **The install card stays on the table** until the person installs or
   dismisses it. Installs matter more than the space it takes.
7. **The service worker is `v4`.** Production runs `v3`; deploying this
   clears every device's cache once. That is intended. Just don't bump it
   again before this ships.
8. **Dura will be open sourced after this launches.** Not part of this
   branch. The repository has not been scrubbed for that yet.

Still open: the `dura` CLI prints emoji and has an `--emoji` flag. It is a
developer tool outside the app.

## Deferred on purpose

- **A real phone.** Everything was checked in Chromium at 390 × 844 (2×) and
  1280 × 860, light and dark, Jacaranda and Msasa. Safari on iOS, the real
  install flow (Share > Add to Home Screen), haptics and safe-area insets on
  a notched phone are unverified.
- **Hearing the sounds.** The cue for each action is checked in code and
  tests; nobody has listened to the mix on a phone speaker.
- **Real Gmail.** Mailer previews were checked in the browser, not in Gmail
  or Outlook.
- **An N+1 on the table.** Bullet flags `Snapshot#by_id` and the bills
  occurrences on home. It predates the rebrand and is a performance fix, not
  a visual one.
- **Guide screenshots** in the Arrange guide are from October and show the
  old look.

## 15 Dec 2026: play and polish after the first day of use

The owner's notes from using the redesign, and what changed (branch `fix/redesign-polish`):

- **Stamps felt sterile.** `/stamps` is an album of perforated, tilted stamps again (emoji, how to earn, postmark date); the table shows a strip of small ones.
- **IOU rows cut off the amount.** The figure has its own line; names wrap. The same rows on Money now sit in a card.
- **Avatars were ovals.** `.avatar.member` picked up the members-list row rule `.member` (56 px min-height, padding). The row rule now excludes avatars.
- **Figures in Geist Mono.** `--font-num`, applied in the utilities layer.
- **Envelopes look like envelopes.** Paper, flap and seal from the envelope's colour on the grid; sealed while there is cash inside.
- **Squashed spacing.** Wider grid gap, more air around the hero, member filter and totals; the month table no longer clips names or overflows at 360 px.
- **Insights could not be read.** The row opens to the whole text; the privacy and AI notices are no longer clamped.
- **The table texture is back**: the original grain, plank seams and wood lines, with inks mixed from the accent so it follows theme and appearance. (A gingham check was tried first; the owner asked for the original pattern.)

BRAND.md "Texture and play" records the rules. Measured: `--text-2`, `--warn` and `--neg` on every envelope paper stay at or above 4.5:1 in light and dark.
