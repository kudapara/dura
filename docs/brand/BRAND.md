# Dura brand and design system

This is the source of truth for the December 2026 rebrand. Where code and this
file disagree, fix the code or change this file in the same pull request.

## The idea

A *dura* is the granary a Shona household shares: one store, filled at harvest,
drawn from through the year, everyone able to see how much is left. The app is
that granary for cash. The old identity told the story with a wooden kitchen
table, kraft paper and handwriting. The new one tells it with one shape and one
colour: bold, flat, geometric, sure of itself.

Principles, in the order they win arguments:

1. **One loud thing per screen.** Usually a number. Everything else is quiet.
2. **Flat and geometric.** Circles, straight stems, one roof angle. No textures,
   no gradients on surfaces, no drop shadows that pretend to be paper.
3. **Ink and paper, plus one colour.** The accent is the user's to choose.
4. **Fast hands.** Recording a spend is the daily act. Nothing slows it down.
5. **Motion explains, sound confirms.** Neither decorates.

## Logo

Files: `app/assets/images/brand/dura-wordmark.svg`, `dura-mark.svg`,
`dura-lockup.svg` (all `currentColor`), and app icons in `docs/brand/icon*.svg`.
`docs/brand/build_logo.py` regenerates them; change the script, not the SVGs.

- **Wordmark.** Lowercase `dura`, drawn from a 100-unit circle and a 36-unit
  stem. The `d` ascender is cut at the roof angle (about 38 degrees). That cut
  is the one custom gesture; never add another.
- **Mark.** The granary: a thatched cone over a round-bottomed store, with a gap
  between them. The app icon is the mark in Ink on Maize.
- **Clear space:** one stem width (36 units, the width of the `d` stem) on all
  sides. **Minimum size:** wordmark 48 px wide, mark 16 px.
- One colour only: Ink, Paper, or Ink on Maize. Never the accent colour on a
  photo, never an outline, never a gradient, never rotated.
- The product name is written **Dura** in sentences. "Kitchen Table" is retired
  as a product name; "the table" stays as the name of the home screen.

## Colour

Authored in OKLCH, with hex fallbacks. Two appearances (light, dark) and a
user-chosen accent theme. `system` appearance follows the device.

### Base

| Token | Light | Dark | Use |
|---|---|---|---|
| `--bg` | `#F7F3EA` Paper | `#15120E` Ink | page |
| `--bg-sunk` | `#EFE9DC` | `#0E0C09` | wells, input track, code |
| `--surface` | `#FFFFFF` | `#201C17` | cards, sheets |
| `--surface-2` | `#FBF8F1` | `#2A2520` | nested surface, hover |
| `--text` | `#15120E` | `#F7F3EA` | primary text |
| `--text-2` | `#5B544A` | `#B8B0A3` | secondary text (AA on bg and surface) |
| `--text-3` | `#7A7265` | `#8F877A` | placeholders, disabled, large text only |
| `--line` | `rgb(21 18 14 / .12)` | `rgb(247 243 234 / .12)` | hairlines |
| `--line-strong` | `rgb(21 18 14 / .24)` | `rgb(247 243 234 / .26)` | input borders |

### Status (same in every theme)

| Token | Light | Dark |
|---|---|---|
| `--pos` | `#1B7A43` | `#63D991` |
| `--neg` | `#B42D1B` | `#FF8E7A` |
| `--warn` | `#8F4E00` | `#FFB85C` |
| `--info` | `#1F5FBF` | `#8DB8FF` |

Each has a `-soft` background made with
`color-mix(in oklch, var(--pos) 14%, var(--surface))`.

### Accent themes

The user picks one. Each theme sets four tokens; nothing else in the CSS may
name a theme colour.

- `--accent`: the fill for primary buttons, the active dock item, progress.
- `--on-accent`: text and icons on that fill (Ink or white, whichever passes 4.5:1).
- `--accent-text`: the accent as text or thin strokes on `--bg` and `--surface`
  (darker in light appearance, lighter in dark; must pass 4.5:1).
- `--accent-soft`: `color-mix(in oklch, var(--accent) 16%, var(--surface))`.

| Theme (`data-accent`) | Named for | `--accent` | `--on-accent` | `--accent-text` light / dark |
|---|---|---|---|---|
| `maize` (default) | the harvest | `#FFC21A` | Ink | `#7A5600` / `#FFC21A` |
| `msasa` | msasa leaves in spring | `#E4572E` | Ink | `#B23A14` / `#FF8A63` |
| `flamelily` | the national flower | `#E8364F` | white | `#C21F38` / `#FF7C8E` |
| `jacaranda` | Harare in October | `#7C5CFF` | white | `#5B3FD9` / `#A995FF` |
| `kariba` | the lake | `#1F7AE0` | white | `#1560B8` / `#74B2FF` |
| `baobab` | the tree | `#1FA463` | Ink | `#12703F` / `#5FD79A` |
| `ink` | no colour at all | `var(--text)` | `var(--bg)` | `var(--text)` |

Verify every pair with a contrast check before shipping, and adjust the hex
(keeping the hue) if one fails. The table is the intent; the measured value wins.

### Envelope colours

Envelopes keep a colour each. Ten flat hues that sit with any accent, each used
as a solid fill with Ink text (`--env-*`): `grain #E9B949`, `clay #E07A4D`,
`rose #E8718D`, `plum #A47BD6`, `sky #5BA4E6`, `teal #37B3A6`, `leaf #5DBB63`,
`moss #9AA84A`, `stone #B5AC9C`, `night #3B4252` (white text). Map the existing
stored envelope colour values onto the nearest of these; do not migrate data
unless the stored values are free-form hex.

## Type

Two families, self-hosted as variable WOFF2 (latin subset), both SIL OFL.

- **Outfit** (`--font-display`): headings, big numbers, buttons, the dock. Its
  round single-storey `a` and `d` echo the wordmark. Weights 500 to 800.
- **Hanken Grotesk** (`--font-text`): body, labels, forms, tables. Weights 400
  to 700. Always `font-variant-numeric: tabular-nums` for money.

Kalam and Bricolage Grotesque are removed.

Scale (rem, 16 px root), `clamp()` between phone and desktop where two values:

| Token | Size / line | Family, weight | Use |
|---|---|---|---|
| `--t-hero` | 3.5 to 5 / 0.95 | display 800, tracking -0.04em | the cash-on-hand number |
| `--t-h1` | 2 to 2.5 / 1.05 | display 700, -0.03em | page titles |
| `--t-h2` | 1.375 / 1.2 | display 700, -0.02em | section titles, sheet titles |
| `--t-h3` | 1.0625 / 1.3 | display 600 | card titles |
| `--t-body` | 1 / 1.5 | text 400 | |
| `--t-sm` | 0.875 / 1.45 | text 400 | hints, secondary |
| `--t-xs` | 0.75 / 1.35 | text 600, +0.04em, uppercase | eyebrows, table headers |
| `--t-num` | 1.5 / 1.1 | display 700 | amounts in lists and inputs |

## Space, shape, elevation

- Spacing: 4 px base. `--s-1` 4, `--s-2` 8, `--s-3` 12, `--s-4` 16, `--s-5` 24,
  `--s-6` 32, `--s-7` 48, `--s-8` 64.
- Radius: `--r-sm` 10, `--r-md` 14, `--r-lg` 20, `--r-xl` 28, `--r-full` 999.
  Buttons and chips are pills (`--r-full`). Cards are `--r-lg`. Sheets `--r-xl`
  on the top corners.
- Elevation is rare. Surfaces separate by colour and hairline first.
  `--e-1` (raised card on hover, dock): `0 1px 2px rgb(0 0 0/.06), 0 8px 24px -12px rgb(0 0 0/.18)`.
  `--e-2` (sheet, popover, toast): `0 24px 64px -24px rgb(0 0 0/.45)`.
- Hit targets: 44 px minimum, 48 px for primary actions.
- Focus: `outline: 3px solid var(--accent-text); outline-offset: 2px` on
  `:focus-visible`. Never removed.
- Layout: phone is one column with 16 px gutters. From 900 px the app gets a
  left rail (logo, navigation, household switcher) and a content area up to
  1080 px wide; the bottom dock becomes the rail. Sheets become centred dialogs
  (max 520 px) on desktop.

## Motion

| Token | Value | Use |
|---|---|---|
| `--d-1` | 120 ms | press, hover, toggles |
| `--d-2` | 220 ms | most UI: reveal, colour, small moves |
| `--d-3` | 360 ms | sheets, page transitions, reorder |
| `--d-4` | 640 ms | celebration only |
| `--ease-out` | `cubic-bezier(.2,.8,.2,1)` | things arriving |
| `--ease-in` | `cubic-bezier(.5,0,.9,.3)` | things leaving |
| `--ease-inout` | `cubic-bezier(.6,0,.2,1)` | things moving across the screen |
| `--spring` | a `linear()` spring with one small overshoot | presses, toggles, the number settling |

Rules: animate only `transform`, `opacity`, `clip-path`, `filter` and colours.
Press feedback is `scale(.97)` over `--d-1`. Things enter from where they came
from. Numbers count to their new value (tabular figures, so nothing jumps).
Under `prefers-reduced-motion: reduce`, and when the user turns motion off in
Settings (`data-motion="off"` on `<html>`), movement becomes a 120 ms fade;
state changes still show. No blanket `animation: none !important`.

## Sound

Synthesised with Web Audio, no files. One master gain and a soft limiter. Warm
and short: sine and triangle voices, a little filtered noise, nothing above
about 2.5 kHz as a fundamental, nothing longer than 600 ms except the fanfare.
Tuned to one pentatonic set (C D E G A) so any two sounds agree, with a nod to
the mbira: quick pluck, soft decay.

| Name | When | Character |
|---|---|---|
| `tap` | a control changes | one soft pluck, 40 ms |
| `open` / `close` | sheet up, sheet down | rising or falling two-note slide |
| `drop` | cash lands in an envelope | low pluck then a short grain rattle |
| `spend` | a spend is recorded | two descending plucks |
| `move` | cash moves between envelopes | pluck that pans left to right |
| `settle` | an IOU is squared | a resolved two-note chord |
| `save` | the piggy is fed | three rising plucks |
| `goal` | a goal or stamp is earned | a five-note mbira run and a held chord, 1.2 s |
| `nope` | an action is refused | one dull low thud |

Off means off: the per-user `sound_enabled` setting silences everything.
Haptics (`navigator.vibrate`) follow the same setting: 8 ms for `tap`, `[12, 40, 12]`
for success, `30` for `nope`.

## Voice

Plain, warm, short. Say what happened and what the number is now. No
exclamation marks except on a goal. No jargon: "cash in", "spend", "move",
"count", "square up".
