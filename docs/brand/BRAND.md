# Dura brand and design system

Source of truth for the December 2026 rebrand. Where code and this file
disagree, fix the code or change this file in the same pull request.
`docs/brand/direction.png` is the approved look: a phone mock of the home
screen in light and dark. When a value here is silent, match that picture.

## The bar

Dura handles a household's money. It should look as considered as the best
financial software: Stripe is the reference for craft. That means precision
over personality:

1. **Quiet surface, exact detail.** Neutral backgrounds, hairline borders,
   small radii, layered soft shadows. Nothing chunky, nothing cute.
2. **The number is the hero.** One figure leads each screen, in tabular
   numerals. Everything else is secondary type.
3. **Colour is information.** Neutrals carry the interface. The accent marks the
   one primary action, selection and focus. Green and red mean money in and
   money out, and are never the accent.
4. **Dense but calm.** Show more per screen than before, with a strict spacing
   grid and clear grouping, so nothing feels crowded.
5. **Fast hands.** Recording a spend is the daily act. Nothing slows it down.
6. **Motion explains, sound confirms.** Short, precise, never decorative.

What is retired: the wooden table, kraft paper, tape, tilted envelope cards,
the Kalam handwriting font, Bricolage Grotesque, emoji as interface icons.

What came back (15 Dec 2026, the owner using the redesign: "the playful nature
is gone, it feels sterile"). Three pieces of the kitchen table return, drawn in
the new system's tokens so they follow the accent theme and light and dark.
See "Texture and play" below.

## Logo

Files: `app/assets/images/brand/dura-wordmark.svg` and `dura-mark.svg` (both
`currentColor`), app icons in `docs/brand/icon.svg`, `icon-maskable.svg`,
`icon-mono.svg`.

- **Wordmark.** Lowercase `dura`, drawn from Inter (SIL OFL) at display optical
  size, weight 700, tracked -4.5%, converted to outlines. One custom gesture:
  the top of the `d` ascender is cut at an angle, rising to the right. Never
  add a second one. `docs/brand/logo.png` shows it.
- **Mark.** The cut `d` of the wordmark. The app icon is the white `d` on the
  default accent (`#5B4FE9`); `icon-mono.svg` is the same on Ink.
- **Clear space:** the height of the `u` on all sides. **Minimum:** wordmark
  56 px wide, mark 16 px.
- One colour only: Ink on light, white on dark or on the accent. Never
  outlined, never a gradient, never rotated, never re-typed in another font.
- The wordmark is a logo, not a headline style: never type "dura" in Inter Bold
  as a stand-in for it. Use the SVG.
- The product is **Dura** in sentences. "Kitchen Table" is retired as a product
  name; "the table" stays as the name of the home screen.

## Colour

### Neutrals

| Token | Light | Dark | Use |
|---|---|---|---|
| `--bg` | `#F6F8FB` | `#0A0F17` | page |
| `--bg-sunk` | `#EEF2F7` | `#070B11` | wells, tracks, code |
| `--surface` | `#FFFFFF` | `#111926` | cards, sheets, inputs |
| `--surface-2` | `#F9FBFD` | `#172131` | hover, nested surface, table header |
| `--surface-3` | `#F1F4F8` | `#1D2839` | pressed, selected row |
| `--text` | `#0B1B2B` Ink | `#E8EEF6` | primary text |
| `--text-2` | `#55657A` | `#9AA8BA` | secondary text |
| `--text-3` | `#617083` | `#8190A4` | placeholder, captions (4.5:1 on every surface) |
| `--line` | `#E3E8EF` | `rgb(255 255 255 / .09)` | hairlines, dividers |
| `--line-strong` | `#878F9A` | `rgb(255 255 255 / .36)` | input borders (3:1 against surface) |

### Money and status (never themed)

| Token | Light | Dark | Use |
|---|---|---|---|
| `--pos` | `#06794F` | `#3FCF8E` | money in, paid, on track |
| `--neg` | `#C0362C` | `#FF8577` | overspent, errors, destructive |
| `--warn` | `#9A5B00` | `#F2B25C` | low, due soon |
| `--info` | `#1F5FBF` | `#7FB2FF` | neutral notices |

Photo and screenshot surfaces (landing only): `--on-photo-text`,
`--on-photo-line`, `--on-photo-hover`, `--photo-scrim-2/3`, and `--device`
(`#0A0F17`, the phone bezel). They are fixed, not themed.

Each has `-soft` (`color-mix(in oklab, <colour> 12%, var(--surface))`) for
badge and banner backgrounds. A spend is not "negative": ordinary outgoing
amounts are `--text` with a minus sign. `--neg` is for overspending and errors.

### Accent themes

The user picks one in Settings. A theme sets only these tokens, and no other
CSS may name a theme colour:

- `--accent`: fill of the primary button, selected states, the focus ring.
- `--on-accent`: text on that fill.
- `--accent-text`: the accent as text or a thin stroke on `--bg` and
  `--surface` (links, the active nav item). Must pass 4.5:1.
- `--accent-soft`: `color-mix(in oklab, var(--accent) 10%, var(--surface))`.

| Theme (`data-accent`) | Named for | `--accent` light / dark | `--accent-text` light / dark | `--on-accent` |
|---|---|---|---|---|
| `jacaranda` (default) | Harare in October | `#5B4FE9` / `#6E62E6` | `#5B4FE9` / `#867EFF` | white |
| `kariba` | the lake | `#1466D6` / `#2E75CF` | `#1466D6` / `#4C93F0` | white |
| `baobab` | the tree | `#0B7D5C` / `#2FB98A` | same as accent | white / Ink |
| `msasa` | msasa leaves in spring | `#C0471B` / `#EE7A4E` | same as accent | white / Ink |
| `flamelily` | the national flower | `#CF2B50` / `#CF3F61` | `#CF2B50` / `#F4627F` | white |
| `maize` | the harvest | `#9C6200` / `#F2B632` | same as accent | white / Ink |
| `ink` | no colour | `var(--text)` | `var(--text)` | `var(--bg)` |

These are intent. Measure every pair (accent vs on-accent, accent-text vs bg and
surface, in light and dark) and adjust lightness, keeping the hue, until each
passes 4.5:1. The measured value wins; update this table.

Measured 2026-12-14 (rebrand build). Changes from the first draft: white on
the dark fills of jacaranda (`#7A70F5`), kariba (`#4C93F0`) and flamelily
(`#F4627F`) was 3.0 to 3.6:1, so the dark *fill* is darker while the dark
*text* value keeps the brighter tone (it needs contrast against `--bg`, not
against white). Maize light `#B67A00` was 3.2:1 with white and as text, so it
moved to `#9C6200`.

A second pass measured every text token on `--surface-3` (pressed and
selected rows) and the status colours on their `-soft` badges. `--text-3`,
msasa, maize, jacaranda's dark text, `--pos` and `--line-strong` moved by a
hair (under 3% lightness) so every pair passes: 172 pairs, 0 failures.

### Envelope colours

An envelope's colour is identification: a 7 px dot beside the name (lists,
tables, pickers), the progress bar, a chart series, and on the table's grid
the envelope itself: paper, flap and seal mixed from the colour (see "Texture
and play"). Text on that paper stays `--text` and `--text-2`. Ten
hues, each with a light and a dark value chosen to read on `--surface`:
`amber #C7880A`, `clay #CC6A3D`, `rose #C2557A`, `plum #8B62C9`, `blue #3B82D6`,
`teal #2FA58E`, `green #4A9E57`, `olive #8A963A`, `slate #7A8799`,
`ink #33415A` (light). Dark values are each lifted a step:
`#D9992B`, `#D57449`, `#D46589`, `#9D74DD`, `#448BDF`, `#35B39A`, `#55AC62`,
`#98A443`, `#7D8A9C`, and ink `#5E6E89` (the light ink vanished on dark
surfaces). Amber light moved from `#D9992B` to reach 3:1 as a meter fill on
white; the ten keys live in `tokens.css` as `--env-<key>`. Stored envelope colours are free hex in the database: map each
existing value to the nearest of these ten with a data migration, and make the
picker offer only these.

## Texture and play

The interface stays restrained; these three things carry the warmth. Each is
built only from tokens, so it changes with the accent and the appearance.

- **The table.** `<body>` wears the first Dura's kitchen-table texture, layer
  for layer: a 5 px grain of dots (`--table-grain`), plank seams every 120 px
  and a fine near-horizontal wood line every 10 px (`--table-wood`), and a
  soft shade from the top (`--table-shade`). The inks are the accent mixed
  with `--text` at 5 to 10%, so the texture follows the theme and the
  appearance. Cards, sheets and bars are opaque and sit on it.
- **Envelopes look like envelopes.** On the table grid (and in groups) a card
  is the back of an envelope: `--env-paper` (the colour at 8%, 14% in dark),
  a pointed flap in `--env-flap` with an `--env-edge` fold line, and a wax
  seal in the full colour on the flap's tip while there is cash inside
  (`data-sealed`). An empty envelope is plain paper with an open ring. The
  list style keeps the dot and bar.
- **Stamps are stamps.** `/stamps` is an album of perforated tiles (a CSS
  mask bites the holes, so the cloth shows through), each set down a little
  askew, with its emoji, how to earn it, and a postmark date in
  `--stamp-seal` once earned. Unearned stamps are grey with a dashed frame.
  The table shows a strip of small ones. Emoji appear here and nowhere else
  in the interface.

## Type

One family for the interface: **Geist** (Vercel, SIL OFL), variable, self-hosted
as WOFF2 (latin subset). It carries headings and body. **Geist Mono** (same
licence, preloaded) sets every figure: amounts, balances, totals, money
inputs, plus codes, tokens and reference numbers. The token is `--font-num`;
the rule lives in the utilities layer of `base.css` (`.num`, `.amt`, `.bal`
and the other figure classes), tracked at -0.035em. Wrap an amount inside a
sentence in `.num` when it should stand out; captions may stay in Geist. No other
typeface in the interface. The wordmark is outlines drawn from Inter and is
the one place Inter appears.

| Token | Size / line (px) | Weight, tracking | Use |
|---|---|---|---|
| `--t-hero` | 44 to 56 / 1.05 | 600, -0.035em | cash on hand |
| `--t-h1` | 24 to 28 / 1.2 | 600, -0.022em | page titles |
| `--t-h2` | 18 / 1.3 | 600, -0.015em | section and sheet titles |
| `--t-h3` | 15 / 1.4 | 600, -0.006em | card titles, list titles |
| `--t-body` | 15 / 1.5 | 400 | body, inputs (inputs are 16 px on phones so iOS does not zoom) |
| `--t-sm` | 13 / 1.45 | 400 or 500 | secondary lines, buttons, table cells |
| `--t-xs` | 11.5 / 1.35 | 500 | captions, meta |
| `--t-label` | 11 / 1.3 | 600, +0.06em, uppercase | eyebrows, column headers |
| `--t-num-lg` | 20 to 22 / 1.2 | 600, -0.02em | amounts on cards |

Headings are 600, never 700 or 800. The cents of a hero amount are set smaller
and in `--text-2`.

## Space, shape, elevation

- **Spacing:** 4 px grid. `--s-1` 4, `--s-2` 8, `--s-3` 12, `--s-4` 16,
  `--s-5` 20, `--s-6` 24, `--s-7` 32, `--s-8` 48, `--s-9` 64.
- **Radius:** `--r-xs` 4 (badges, checkboxes), `--r-sm` 6 (inputs, small
  buttons), `--r-md` 8 (buttons), `--r-lg` 10 (cards), `--r-xl` 14 (sheets,
  dialogs), `--r-full` for avatars, dots and switches only. No pill buttons.
- **Elevation** (light; in dark, shadows become a 1 px ring of
  `rgb(255 255 255 / .07)` and a darker drop):
  - `--e-1` card: `0 0 0 1px rgb(14 30 55 / .07), 0 2px 5px rgb(14 30 55 / .06), 0 1px 1.5px rgb(0 0 0 / .04)`
  - `--e-2` raised, popover, dock: `0 0 0 1px rgb(14 30 55 / .06), 0 7px 14px -4px rgb(50 50 93 / .14), 0 3px 6px -3px rgb(0 0 0 / .12)`
  - `--e-3` sheet, dialog, toast: `0 0 0 1px rgb(14 30 55 / .05), 0 30px 60px -12px rgb(50 50 93 / .25), 0 18px 36px -18px rgb(0 0 0 / .3)`
  - Primary button: `0 1px 1px rgb(0 0 0 / .14), 0 2px 5px rgb(40 40 90 / .18), inset 0 1px 0 rgb(255 255 255 / .16)`
- **Controls:** buttons are 40 px tall (44 px for the main action on a phone),
  13 to 14 px text at weight 600. Every tappable thing has a 44 px hit area
  even when it looks smaller. Three button ranks: primary (accent fill, one per
  view), secondary (surface with `--e-1`), tertiary (text in `--accent-text`).
  Destructive is a secondary button with `--neg` text until the confirming step.
- **Focus:** `outline: 2px solid var(--accent); outline-offset: 2px`, plus a
  4 px `--accent-soft` halo on inputs. Always visible on `:focus-visible`.
- **Icons:** one set of 1.5 px stroke line icons at 16 and 20 px. No emoji as
  interface icons.
- **Layout:** phone is one column with 16 px gutters and a bottom tab bar. From
  960 px: a 232 px left rail (wordmark, navigation, household switcher), a
  content area up to 1120 px on a 12-column grid, and forms that open as a
  right-hand drawer or centred dialog (max 480 px), never a bottom sheet.
  Ordinary pages are 760 px wide; a page that is the full-page version of a
  sheet (an entry, the piggy bank) is 560 px; the table and the styleguide use
  the full 1120 px.

## Navigation

One list of destinations (`NavigationHelper`) drawn three ways, so the tab
bar, the rail and the hubs can never disagree:

| Section | Holds | Phone | Desktop |
|---|---|---|---|
| Table | envelopes, the piggy bank card, IOUs, Arrange | tab | rail |
| Plan | Bills, Expected income, Shopping lists, Paying off debt, Coach | tab, opens the Plan hub | rail group |
| Spend | the daily act | the raised centre tab, opens the spend sheet | "Record spend" under the switcher, key `S` |
| Money | Activity, Month summary, Stamps, Piggy bank, Loans, Funding sources, Count everything, Scan a receipt, Mukando | tab, opens the Money hub | rail group (Stamps, Count and Scan stay on the hub) |
| You | Settings, Appearance, Stamps, Help, sign out | tab, opens the account menu | the person at the foot of the rail |

- Every feature is at most two taps from the table: a tab, then a hub row.
- Every page below the top level has one back link, to its parent in this
  model (`back_link`, `nav_parent`), never "Back to the table".
- Forms that belong to one moment (spend, cash in, move, count, square up,
  pay a bill) open in the sheet and keep the page underneath. Turbo frame
  navigation inside the sheet never starts a page view transition.

## The table's three styles

Each person picks how their envelopes sit, per household (Arrange):

- **Grid**: cards side by side, the default and the picture in
  `direction.png`.
- **List**: one row per envelope, name, balance and a thin meter.
- **Groups**: envelopes in the household's named sections (shared by
  everyone at the table), each with its total.

The order and the groups are the household's; the style is the person's.

## Components

One pattern per job; the styleguide (`/styleguide`, "Patterns") shows each.

- **Page header.** Index pages: plain `h1`, no icon, one hint line, at most
  one primary action on the right (`.page-head`). One thing (a bill, debt,
  loan, list, receipt, expected income): icon tile, title, hint and a single
  `details.more-menu` for the rest (`.detail-head`). Popover menus are only
  for the account and household switchers.
- **Link rows.** Anything that goes somewhere: icon, name, one line of
  context, the figure that matters and a chevron (`.hub-list` / `.hub-row`).
- **Notice rows.** On the table, everything that wants a look (a bill due,
  a receipt to check, an IOU, the tour, a policy change, the install prompt)
  is a row in one card (`.nrow`), in the side column from 1200 px, never a
  card per notice.
- **Money input.** `money_input`: the currency symbol inside the field,
  tabular figures, decimal keyboard, two decimals when prefilled (1.20, not
  1.2), sizes `sm`, default and `hero`. No `.affix` wrappers for money.
- **Field errors.** One `.field-err` under the field, an icon drawn by CSS,
  hidden when empty; the refused field shakes once (`refuse()`), reduced to a
  colour change under reduced motion.
- **Range.** `.range-row`: label and help on the left, the slider on the
  right (Appearance > Volume, the debt plan's extra).
- **Empty states.** Icon, a heading that names what is missing, one hint,
  then the page's own primary button. One per page.
- **Confirm dialog.** Every `data-turbo-confirm` opens Dura's dialog, not the
  browser's: the question as the title, the consequence as the hint, Cancel
  focused, the confirming button red for delete, archive, revoke, remove,
  leave, close, discard, sign out and forgive. Centred from 960 px, a bottom
  sheet on a phone.
- **Toasts.** The result of a sheet, at most three, newest at the bottom, at
  most one action (Undo goes through the toast's action, never a separate
  bar). A toast that arrives while a sheet is open shows inside it so it stays
  tappable: above the sheet on a phone, at the drawer's foot on desktop.
- **Money in text.** Always cents (`$45.00`) and a true minus (U+2212) via
  `Money.format` / `money`; key/value figures never wrap.

## Motion

| Token | Value | Use |
|---|---|---|
| `--d-1` | 100 ms | press, hover, toggle |
| `--d-2` | 180 ms | fades, colour, small moves |
| `--d-3` | 280 ms | sheets, drawers, page transitions, reorder |
| `--d-4` | 500 ms | number roll, the rare celebration |
| `--ease-out` | `cubic-bezier(.16,1,.3,1)` | things arriving |
| `--ease-in` | `cubic-bezier(.7,0,.84,0)` | things leaving |
| `--ease-inout` | `cubic-bezier(.65,0,.35,1)` | things crossing the screen |
| `--spring` | a `linear()` spring, about 6% overshoot | switches, the sheet settling |

Animate only `transform`, `opacity`, `clip-path`, `filter` and colour. Press is
`scale(.98)`. Lists stagger at 20 ms per row, eight rows at most. Amounts roll
to their new value. Celebration is restrained: a checkmark that draws itself
and a brief accent glow, not confetti raining over the screen. Under
`prefers-reduced-motion: reduce`, or `data-motion="reduced"` on `<html>`,
movement becomes a 100 ms fade and state changes still show. No blanket
`animation: none !important`.

## Sound

Synthesised with Web Audio, no files; one master gain and a limiter. The
character is a quiet, well-made instrument: soft sine and triangle plucks with
fast attack and short decay, all from one pentatonic set (C D E G A) so any two
agree. Peak level is low; most cues are under 200 ms.

| Name | When | Character |
|---|---|---|
| `tap` | a control changes | one soft tick, 30 ms |
| `open` / `close` | sheet or drawer | two notes rising, two falling, 90 ms |
| `drop` | cash lands in an envelope | one low, round pluck |
| `spend` | a spend is recorded | two soft descending plucks |
| `move` | cash moves between envelopes | one pluck panning from source to target |
| `settle` | an IOU is squared | a resolved two-note chord |
| `save` | the piggy bank is fed | three rising plucks |
| `goal` | a goal or milestone is reached | a five-note run and a held chord, under 1 s |
| `nope` | an action is refused | one dull low note |

Sound is **off by default** (`User#sound_enabled` defaults to false for new
people) and turned on in Settings > Appearance, which also has a per-device
volume slider (stored in `localStorage`, 0 to 1). The setting silences
everything, read live. Haptics (`navigator.vibrate`) follow it: 8 ms for
`tap`, `[10, 40, 10]` for success, `24` for `nope`.

Exactly one cue per action. The effect script a controller returns names the
cue (`["fly", delay, from, to, cue]` or `["sfx", delay, name]`); `lib/sound`
drops a repeat of the same cue within 40 ms, so a broadcast and the response
to the same request never double it. A refused form plays `nope` once, through
`refuse()`. There is no confetti and no emoji in any message.

## Voice

Plain, exact, short. Say what happened and what the number is now. Sentence
case everywhere. No exclamation marks. The words are "cash in", "spend",
"move", "count", "square up".
