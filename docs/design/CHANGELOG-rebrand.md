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

1. **Sound for existing people.** New people start with sound off. Existing
   rows keep their stored `sound_enabled` (the column default is still
   `true`), so everyone who has used Dura before will hear the new cues on
   their next visit. Turn them off in a data migration, or leave them on?
2. **"Savings pot" or "Piggy bank".** The navigation and hubs say "Savings
   pot"; the pot itself is still named "Piggy bank" by default, and loans are
   "Loans from the piggy". Pick one word for both.
3. **No "what's new" guide for the rebrand.** The guide count is pinned by
   tests and the guides already describe the new product. Add one if you
   want a release note people can read.
4. **The `dura` CLI** still prints emoji and has an `--emoji` flag. It is a
   developer tool outside the app; change it to match the brand?
5. **The service worker is `v4`.** Production runs `v3`; deploying this
   clears every device's cache once. That is intended. Just don't bump it
   again before this ships.
6. **The install card on the table** shows for everyone until they install
   or dismiss it. For an established household on a phone it pushes the
   envelopes below the fold until then. Keep it on the table, or show it only
   in Settings after the first week?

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
