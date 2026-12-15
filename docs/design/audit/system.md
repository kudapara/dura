# Dura: system-level and cross-cutting audit

Source: `/home/kuda/work/dura-wt-baseline` (frozen main). All paths below are relative to it unless absolute.
Evidence: screenshots and measurements in `/tmp/claude-1000/-home-kuda/81a46ca9-1df7-4250-b172-5e9ea034910b/scratchpad/audit/system/` (landing at 390 and 1440 px in light and dark, public pages, `measure2.json`). The script is `…/scratchpad/tools/sysaudit.mjs`.

**Method note.** The app server at :3047 stopped answering partway through my run (I did not start or stop it). The landing and public-page captures finished first. Signed-in checks (sheet focus walk, tap-target sweep, 200 % zoom of the table) did not run. Instead those findings come from reading the code and from the existing app screenshots in `audit/core` and `audit/manage`. `measure2.json` holds landing measurements, because the sign-in step fell through to `/`. All contrast ratios were computed offline from the token hex values (WCAG 2.x relative luminance).

Severity scale: **critical** = blocks the rebrand or fails WCAG AA badly; **major** = real user harm or large rework risk; **minor** = local defect; **polish** = craft.

---

## 0. One-page summary: the highest-value changes

1. **Split `--accent` into brand and semantic roles before adding a user-chosen accent (critical).** Today `--accent` is the brand colour and also "success / positive / closed / OK" (`application.css:18`, `.lpill.closed` 891, `.mk-pill.ok` 966, `.bills .lpill.paid` 1052, `.pill.on` 831, `.tour-steps li.next` 604). If a user picks red, "paid" turns red. Introduce `--brand`, `--brand-ink`, `--success`, `--danger`, `--warning`, and let only `--brand*` follow the user setting.
2. **Remove the 58 raw hex values and 28 rgba values that bypass tokens in `application.css`, plus 20 hex and 16 rgba in `landing.css` (critical for theming).** The worst offenders are the 14 copies of `#2A2118`, 6 of `#5A4632`, 3 of `#3D6A45` (the old accent, hard-coded in the tour popover at 582 and 586) and 3 of `#4F6B45`. The `#4F6B45` cases are the text colours that fail in dark mode (2.29:1 to 2.64:1).
3. **Dark mode is broken in several places (critical).** `--paper` stays light in dark (#FFF4E0) while `--ink` becomes light (#F4EADB). Any paper surface that inherits text colour gets **1.09:1**, for example `.coach-card` (1151, coach "drafted change" cards). `--ok` (#3E7D57) is never overridden (2.78:1 in dark). White text on the dark accent in `.th-count` (264) and the landing `.dev-n` (472) is **1.6:1**.
4. **The focus ring is invisible in light mode (critical, WCAG 2.4.7 / 2.4.13 / 1.4.11).** `--gold` #E8B93A against the table is **1.46:1** and against the sheet **1.73:1** (`application.css:59`; landing 48). Use a two-tone ring (`--focus` derived from ink, with a halo).
5. **The bottom sheet is not a real modal (major).** `layouts/application.html.erb:37-41` and `sheet_controller.js` have no focus move unless a field has `[autofocus]`, no focus trap, no `inert` on the page behind, no return focus on close, a generic `aria-label="Sheet"` instead of `aria-labelledby` the sheet title, and Escape is bound on `window` even when the tour dialog is on top. Move to a native `<dialog>` with `showModal()`, which brings the trap, Escape, `inert` and top-layer for free.
6. **One token architecture shared by the app, landing, offline page and email (major).** Today there are four separate palettes: app (`application.css:6-43`), landing (`landing.css:6-30`, its own names `--bg`/`--surface`/`--ink-2`), `public/offline.html:13-14`, and email "bone + forest" (`email_helper.rb:8-11`, #EEF0E8 / #2F5A3A). The landing `theme-color` metas (#EEF0E8 / #0F1713, `layouts/landing.html.erb:61-62`) match **neither** the landing background nor the app.
7. **The appearance switch does not exist yet, but the CSS pretends it does (major).** `:root[data-theme="dark"|"light"]` blocks (37-43, 470, 486-487, 711) are dead: nothing in `app/` sets `data-theme`. Build the light / dark / system preference on `<html data-appearance>` from the server, with `color-scheme` and `theme-color` rendered per user.
8. **Replace the blanket reduced-motion kill switch (major).** `*{animation:none!important;transition:none!important}` (`application.css:298`, `landing.css:455`) removes the colour and opacity feedback that reduced-motion users still want, and its `!important` makes it impossible to write calmer alternatives. Replace it with motion tokens that collapse under `prefers-reduced-motion`, plus an in-app "Reduce motion" setting.
9. **Rebrand cache trap in the service worker (critical for launch).** `pwa/service-worker.js:58` serves `/icon-*.png`, `/apple-touch-icon.png` and `/favicon-48.png` cache-first with no digest. Installed users keep the old icons forever unless `VERSION` (line 14) is bumped and the icon URLs change. Push notifications also use the full-colour icon as `badge` (lines 117-118), which Android renders as a white square.
10. **Performance on a cheap Android over 3G (major).** Every page, the landing included, modulepreloads all **45** JS modules (329 KB raw, about 103 KB gzip), including `sortablejs`, `activestorage`, the recap canvas renderer and the scan controller (`config/importmap.rb`, `controllers/index.js` uses `eagerLoadControllersFrom`). The app CSS is one 92 KB file (20 KB gzip) that blocks rendering. The app loads 124 KB of fonts (Bricolage 76 KB variable, not subset, plus two Kalam weights). Fix: lazy-load controllers, keep landing JS to `install` and `reveal`, use one subset variable font with WOFF2 under about 35 KB, and split the CSS (see §1.6).
11. **The Rails stock error pages are still shipped (major, brand).** `public/400/404/406/422/500.html` show the red Rails "Not Found" page and never say Dura (screenshot `pub-404.png`). Only `offline.html` is branded.

---

## 1. CSS architecture

### 1.1 Inventory
- `app/assets/stylesheets/application.css`: 1165 lines, 91.7 KB raw, 20.3 KB gzip. It is a single file grown by accretion, and its section headers record the history: "Rails build additions" 300, "taste refresh additions" 411, "tactile & warm" 446, then feature blocks for scan 489, tour 569, install 637, table styles 660, arrange 740, consent 798, loans 866, debts 910, mukando 961, bills 1031, recap 1067, shop 1078 and coach 1126.
- `app/assets/stylesheets/landing.css`: 492 lines, 37.7 KB raw, 9.4 KB gzip. It redefines its own tokens and duplicates the envelope component (`.demo .env*`, 133-161, a copy of `application.css:88-113`).
- Propshaft serves both whole, through `stylesheet_link_tag "application"` (`layouts/application.html.erb:28`) and `"landing"` (`layouts/landing.html.erb:91`).

### 1.2 The current token set (`application.css:6-43`)
| Group | Tokens | Problem |
|---|---|---|
| Surfaces | `--table --table-2 --sheet --paper` | Metaphor names; `--paper` is not themed in dark (stays #FFF4E0) |
| Ink | `--ink --ink-soft --marker` | `--marker` (#2A2118) is "ink on kraft", but 14 literal `#2A2118` copies ignore it |
| Material | `--kraft(-d,-l) --bill(-d,-l) --pig(-d) --gold --stamp --tape --grain --wood` | All skeuomorphic and all go away in the new direction |
| Semantic | `--accent --accent-ink --neg --pos --warn --ok` | `--pos` equals the accent in dark; `--ok` has no dark value; there is no "info" |
| Shape | `--r-sm 8 --r-md 12 --r-lg 18` | Plus 12 more literal radii (6, 4, 3, 2, 9, 10, 14, 16, 22, 999) |
| Motion | `--ease` only | 7 distinct cubic-beziers across the CSS and JS, and 10 distinct durations (.15s to 1s) |
| Elevation | `--shadow --shadow-sm` | Plus 11 bespoke shadows with brown rgba (100, 184, 448, 466, 473, 491, 574, 619, 640, 760 and others) |
| Type | `--hand --ui` | No type scale: 34 distinct rem font sizes in the app CSS |
| z-index | none | Literal 0, 3, 5, 6, 20, 40, 50, 60×3, 70, 80, 1000 |
| Spacing | none | Every margin and padding is a literal px value |

### 1.3 Raw values that bypass tokens

**`application.css`: 58 hex literals outside the token block.** By line:
89, 91, 93, 102, 106, 109, 112 (×2), 113, 119, 121, 174 (×2), 177, 178, 179 (×2), 183 (×2), 240, 241, 247, 258, 261, 264, 294 (×3), 356, 361, 440, 457, 459, 460, 463, 464, 466 (×2), 467, 469, 485, 487, 511, 513, 516, 518, 519, 574, 577, 581, 582 (×2), 583, 586, 613, 618 (×4), 633, 697, 704, 706, 708, 751 (×2), 819, 824, 872, 1103.

Grouped by what they should become:
- `#2A2118` (×14: 179, 258, 261, 463, 466, 511, 519, 574, 581, 582, 633, 697, 706, 751, 819) → `--on-paper` (ink on a light surface that stays light in dark).
- `#5A4632` / `#54412F` / `#5C4A39` / `#6B563F` / `#7a5a32` / `#8A6630` (109, 174, 178, 241, 467, 469, 513, 516, 518, 577, 583, 708) → `--on-paper-muted`.
- `#3D6A45` (582 ×2, 586) is the old accent hard-coded into the tour popover. A user accent will never reach the welcome tour.
- `#4F6B45` (121, 872, 1103): "ahead" and "got" text. **2.29:1 to 2.64:1 in dark.** Replace with `--success`.
- `#B5651D` / `#b5651d` (112, 119, 240, 247): meter warning, and fallbacks written as `var(--kraft-d,#b5651d)` with a different colour from the token they fall back from.
- `#9A7419` (356, 824), `#B8862B` (179, 183, 613): gold variants → `--warning-strong`.
- `#fff` / `#000` inside `color-mix` (89, 93, 102, 457, 459, 460, 704, 751) for pressed edges and tints → should be relative-colour or OKLCH lightness shifts of the base token.
- Pure decoration: 106 `#d55a48` seal, 294 `#fff3c4 #b8891c #c99a24` coin, 466 `#FFF1B8` sticky note, 618 sticker gradient, 177/485/487 stamp papers, 91 `#1C3321`. These leave with the skeuomorphism.

**`application.css`: 28 rgba literals** (lines 97, 100, 101, 106, 110, 166, 184, 194, 261, 448, 454, 466, 473, 491, 571, 572, 574, 581, 585, 619, 640, 727, 760, and others). They are all brown-tinted shadows or scrims, such as `rgba(70,40,15,…)` and `rgba(10,20,15,.55)` for the veil at 194. They should become `--shadow-*` and `--scrim` tokens.

**`landing.css`: 20 hex literals** (64, 65, 66, 99, 103, 138, 141, 143, 148, 153, 155, 157, 158, 194, 196, 259, 305, 309, 318, 472) and **16 rgba** (55, 64, 66, 67, 100, 146, 151, 152, 156, 196, 221, 224, 255, 321, 324, 328). `#FBF3E4` (64, 66, 318) is the "light on photo" colour for the closing band. `.dev-n` at 472 hard-codes `color:#fff` on `--accent`, which is 1.6:1 in dark.

**Outside CSS (they also block theming):**
- `app/models/envelope.rb:3-4`: `COLORS = %w[#CDA772 …]` and `PIGGY_COLOR`. These are stored per envelope in the database and rendered inline as `--c` in `tables/_envelope_card.html.erb:5`. **The envelope palette is user data, not CSS.** The rebrand needs a palette key (for example `"clay"`, `"sage"`) stored instead of hex, with a migration that maps the 8 old hex values to keys, and CSS `[data-hue=sage]{--c:…}` with light and dark values.
- `app/views/tables/_pig_svg.html.erb:7,10-12`: 7 literal fills (`#f6d77a`, `#7a3446`, `#3a2128`).
- `app/views/households/new.html.erb:5`: inline `--c:#CDA772`.
- `app/helpers/application_helper.rb:39`: `bills()` writes inline `style="top:…;transform:rotate(…)"`. Fine to keep as geometry, but it is decorative skeuomorphism.
- `app/javascript/lib/fx.js:83-84`: confetti colours `#7FA67A`, `#4E7A55`, `#E8B93A`.
- `app/javascript/controllers/recap_controller.js:14-22`: fallback hex values. Note it reads **live page tokens**, so in dark mode the share card renders dark with light "paper", which is probably not what anyone wants on Instagram. Give the share card its own fixed palette, `--share-*`.
- `app/helpers/email_helper.rb:8-11` and `layouts/mailer.html.erb:23-31`: a separate email palette (see §6).
- `app/views/digests_mailer/weekly.html.erb:45`: inline `color:#A3402F`.

### 1.4 Duplicated, dead and conflicting rules
- **Redefined later in the file (the second rule silently changes the first):**
  - `.card` 327 (border 1px) and 449 (border 0, ruled-paper background)
  - `.panel` 196 and 448
  - `.iou` 74 and 462
  - `.insight` 355 and 466 (border gold, then border 0)
  - `.hh` 64 and 453
  - `.auth .brand` 343 and 482
  - `.ibtn` 69 and 308
  - `.slot` 84 and 302
  - `.dock .main` 191 and 311 (identical)
  - `.dock a` 309 and 456
  - `.top .icons` 353 (`flex-wrap:wrap`) and 558 (`nowrap`)
  - `.scan-line` 531 (flex) and 561 (grid)
  - `.mk-entry` 972 and 990
  - `.loan-acts` 905 and 942
  - `.loan-notice .btn.review` 954 and 958
  - `.meter i` 111 (`var(--marker)`) and 113 (`#6B8F5E`; the first is dead)
  - `.mk-pool .kv.total` 975 and 1002
- **Copies:**
  - `.visually-hidden` 404 and `.sr-only` 665
  - `.lpill` 887 and `.mk-pill` 965 (identical)
  - `.bills .bill-row` and `.go` (1036, 1041) against `.shop .bill-row` and `.go` (1081, 1086)
  - the envelope component in `landing.css:133-161` against `application.css:88-113`
  - `.install-ios` and `.install-n` in both files with different values
- **Name collisions:** `.tick` is three different things: a consent checkbox label (806), a tour step marker (602) and a grocery tick button (1106). Today they only work because of descendant context.
- **Dead selectors:** `.coach-out` 287, `.editenv` 290, `.lightbox` 297 (no match in views, helpers or JS), and the `[data-theme]` blocks 37-43, 470, 486-487, 711. `.tsp-scattered/-groups/-list` look dead to grep but are built dynamically, so keep them.
- **Specificity traps:**
  - 11 `!important` in the app CSS (298, 404, 405, 432, 658, 670, 696, 759, 846, 909, and others) and 2 in landing.
  - ID selectors for consent and account close (844-864: `#consent .btn:disabled`, `#agreement …`, `#account-close …`).
  - `--tilt:0deg!important` (670, 696) to beat an inline style.
  - `.danger{…!important}` (405) means any component that wants a danger variant has to use `!important` too.
- **Ordering traps:** the "tactile & warm" block (446-487) restyles components defined 300 lines earlier, so any new component rule placed between them loses. In the migration, every component must live in exactly one place.

### 1.5 How dark mode works today
- Two copies of the same dark values: `@media (prefers-color-scheme:dark){:root:not([data-theme="light"])…}` (28-36) and `:root[data-theme="dark"]` (37-43). The second is unreachable.
- `filter:brightness(.9) saturate(.95)` on paper objects (484-487, 711-712). Filters are costly on low-end GPUs and blur text rendering. They also do not fix contrast: `--paper` stays #FFF4E0 while `--ink` becomes #F4EADB, so `.coach-card` (1151, `background:var(--paper)` with inherited colour) is **1.09:1**.
- No `color-scheme` declared on `:root` in the app (landing has it, 20 and 30). Native form controls, scrollbars and `select.inp{appearance:auto}` (341) render light-on-dark wrongly.
- Server-rendered `theme-color` metas are hard-coded (`application.html.erb:12-13`).

### 1.6 What a per-user theme (accent + appearance) needs
**Facts that constrain the design:**
- Table cards are rendered **once for all household members** (`_envelope_card.html.erb:1` comment; Ledger::Broadcaster) and pushed over Turbo Streams. The accent therefore **cannot** be baked into HTML. It must be CSS custom properties on `<html>`, set per viewer.
- Morph refreshes (`<meta name="turbo-refresh-method" content="morph">`, `application.html.erb:21`) keep `<html>` attributes, so a theme attribute set server-side survives.

**What must become derived from the accent:**

| Today | Becomes |
|---|---|
| `--accent` | `--brand` (the user's hue) |
| `--accent-ink` | `--on-brand`, computed: white or near-black by OKLCH lightness |
| `color-mix(in srgb,var(--accent) 60%,#000)` (457, 459, 460) | `--brand-press` |
| `color-mix(…accent 22%…)` focus glow (215) | `--brand-ring` |
| `color-mix(…accent 9%…)` tints (809; landing 411) | `--brand-tint` |
| `.dots i`, `.tour-bar span`, `.install-n`, `.th-count`, `.coach-msg.user`, `.dock .main`, `.btn.pri`, `.page h1 .ico`, links in `.prose`, `.live` | follow `--brand*` |
| `--pos`, `.lpill.closed`, `.mk-pill.ok`, `.bills .lpill.paid`, `.pill.on`, `.saved` | `--success` (fixed, **not** accent) |

**Hard-coded values that block it:** 582 and 586 (tour uses #3D6A45), 264 (`#fff` on accent), landing 472, `fx.js:83-84`, `email_helper.rb:10`, the manifest `theme_color` (`pwa/manifest.json.erb:13`) and both layouts' theme-color metas.

**Implementation (no build step):**
```css
/* tokens/theme.css */
:root{ --brand-h: 152; --brand-c: .12; }                 /* default, overridden inline */
:root{ --brand: oklch(.52 var(--brand-c) var(--brand-h));
       --brand-press: oklch(from var(--brand) calc(l - .08) c h);
       --brand-tint:  oklch(from var(--brand) .95 calc(c * .35) h);
       --brand-ring:  oklch(from var(--brand) l c h / .35);
       --on-brand: oklch(from var(--brand) clamp(0, (.62 - l) * 999, 1) 0 0); } /* white below L .62, black above */
[data-appearance=dark]{ --brand: oklch(.78 var(--brand-c) var(--brand-h)); }
```
- Render `<html data-appearance="light|dark|system" style="--brand-h:…;--brand-c:…">` from `Current.user`.
- For `system`, use `@media (prefers-color-scheme:dark){[data-appearance=system]{…}}`, with one source of dark values. Write them once, for example as a `@layer` block, and include it under both selectors.
- Offer a curated set of 8 to 10 accents (hue + chroma pairs validated against both surfaces), not a free picker: free hue + chroma cannot guarantee 4.5:1 for `--brand` as text.
- Relative colour syntax works in Chrome 119+, Safari 16.4+ and Firefox 128+. The app already gates on modern browsers (`application_controller.rb:7`). Give a server-computed fallback for `--on-brand` in case of older Android WebView.
- Update `theme-color` live in the settings page with JS (`document.querySelector('meta[name=theme-color]').content = …`). The manifest `theme_color` stays the brand default; a per-user manifest is possible via `manifest.json.erb` reading `Current.user`, but the browser caches it.

### 1.7 Proposed token architecture
Three layers, each in its own file:

**Primitives (`tokens/primitives.css`, never used by components)**
- Neutrals in OKLCH, warm-tinted: `--n-0` (off-white `oklch(.985 .006 85)`) through `--n-1000` (near-black `oklch(.17 .01 60)`), 12 steps.
- Accent ramp generated from `--brand-h/c`: `--brand-50…900` via relative colour.
- Fixed semantic hues: `--red-*`, `--amber-*`, `--green-*`, `--blue-*`, 5 steps each.
- Envelope hues: `--hue-clay`, `--hue-sage` and so on, 8 of them, each with light and dark values.

**Semantic (`tokens/semantic.css`, swapped by appearance)**
- Surfaces: `--bg`, `--surface`, `--surface-raised`, `--surface-sunken`, `--surface-inverse`.
- Text: `--text`, `--text-muted`, `--text-subtle`, `--text-inverse`, `--text-on-brand`.
- Borders: `--border` (at least 3:1 against `--surface`, for inputs and WCAG 1.4.11), `--divider` (decorative), `--focus`.
- Brand: `--brand`, `--brand-press`, `--brand-tint`, `--brand-ring`, `--on-brand`.
- Status: `--success`, `--danger`, `--warning`, `--info`, each with a `-tint` and an `on-` value.
- `--scrim`.

**Component (`components/*.css`, local to a component)**
Examples: `.btn{--btn-bg:var(--brand);--btn-fg:var(--on-brand)}`, `.envelope{--env:var(--hue-clay)}`.

**Scales**
- **Type:** two families (display geometric heavy, text grotesk) or one variable family with a heavy display axis. Use a fluid 1.25 ratio scale: `--fs-xs .8125rem`, `--fs-sm .875`, `--fs-md 1`, `--fs-lg 1.25`, `--fs-xl 1.5`, `--fs-2xl 2`, `--fs-3xl clamp(2.25rem,8vw,3.5rem)` (the balance figure, replacing `.onhand` at 65), `--fs-4xl clamp(2.75rem,1.2rem+4.4vw,5rem)` (landing hero). Line heights `--lh-tight 1.05`, `--lh-snug 1.25`, `--lh-body 1.5`. Tracking `--tr-display -.04em`. Use tabular figures (`font-variant-numeric`) as a utility, not a selector list (56).
- **Spacing:** 4-px base, `--s-1 4`, `--s-2 8`, `--s-3 12`, `--s-4 16`, `--s-5 20`, `--s-6 24`, `--s-8 32`, `--s-10 40`, `--s-12 48`, `--s-16 64`.
- **Radius:** flat geometric suggests few: `--r-0 0`, `--r-1 6`, `--r-2 12`, `--r-3 20`, `--r-pill 999px`. Collapse the 12 literals.
- **Elevation:** flat brand means mostly borders. `--elev-0` none, `--elev-1` a 1 px border plus a 0 2 0 hard offset (crisp, not blurry), `--elev-2` for sheets (one soft shadow), `--elev-3` for toasts. Shadow colour is `oklch(0 0 0 / x)`, never brown.
- **Motion:** `--dur-instant 80ms`, `--dur-fast 140ms`, `--dur-base 220ms`, `--dur-slow 360ms`, `--dur-deliberate 600ms`. Easings: `--ease-out cubic-bezier(.2,.8,.2,1)`, `--ease-in-out cubic-bezier(.65,0,.35,1)`, `--ease-spring linear(…)`, `--ease-bounce linear(…)` (see §3.4). Under reduced motion, set `--dur-*` to `0.01ms` for movement tokens only.
- **z-index:** `--z-base 0`, `--z-raised 10`, `--z-sticky 20` (dock), `--z-overlay 40` (veil), `--z-dialog 50`, `--z-popover 60` (scan menu), `--z-toast 70`, `--z-fx 80` (confetti; must sit *below* toasts, today it is above them at 70 vs 80), `--z-drag 1000`. A native `<dialog>` uses the top layer, which removes most of these.

### 1.8 File split Propshaft can serve with no build step
Propshaft fingerprints every file under `app/assets/stylesheets` and rewrites `url()` references. It does **not** resolve `@import` for you, but it does rewrite `@import url("x.css")` paths to their digests. Even so, browser `@import` chains serialise requests. That is bad on 3G, so use **separate `<link>` tags** in a fixed order, with HTTP/2 (Thruster) multiplexing.

```
app/assets/stylesheets/
  00-layers.css        @layer reset, tokens, base, components, features, utilities;   (tiny, first)
  10-tokens.css        @layer tokens { primitives + semantic + appearance + motion + reduced-motion }
  20-base.css          @layer base { reset, body, type, focus, a, forms }
  30-components.css    @layer components { btn, input, chip, card, list, pill, sheet, dock, toast, envelope… }
  40-app.css           @layer features { table, ledger, cash-in, scan, tour, install, arrange }
  41-money.css         @layer features { loans, debts, bills, mukando, shop, coach, recap, consent }
  90-utilities.css     @layer utilities { sr-only, tabular, stack, cluster }
  landing.css          @layer features { landing-only sections }   (loaded only by layouts/landing)
  legacy.css           @layer legacy (lowest)  ← today's application.css, shrinking
```
In `layouts/application.html.erb`: `stylesheet_link_tag "00-layers", "10-tokens", "20-base", "30-components", "40-app", "41-money", "90-utilities", "data-turbo-track": "reload"`. The landing layout links the first four, then `landing`.

`@layer` makes order explicit and kills the specificity wars: a utility beats a component with no `!important`. Declare `legacy` **first** in the `@layer` list so every new layer beats it.

Optional: `media` attributes can make feature CSS non-blocking, but on Turbo pages it is simpler to keep all of it. The total gzip drops once the skeuomorphic decoration goes.

### 1.9 Migrating without breaking 240 templates
1. **Wrap the current file in `@layer legacy { … }`.** This changes nothing visually, since all rules sit in one layer, and it lets new layers override it cleanly.
2. **Alias old tokens to new ones** in `10-tokens.css`: `--table:var(--bg); --sheet:var(--surface); --ink-soft:var(--text-muted); --accent:var(--brand); --accent-ink:var(--on-brand); --neg:var(--danger); --pos:var(--success); --gold:var(--focus)…`. The whole app re-skins at once, and every hard-coded hex shows up as a visible leftover, which is easy to find.
3. **Replace the 58 + 20 hex literals** with semantic tokens (list in §1.3). Each is a one-line change.
4. **Rebuild components one at a time** in `30-components.css` with the **same class names** (`.btn`, `.btn.pri`, `.inp`, `.chip`, `.card`, `.list`, `.kv`, `.lpill`, `.dock`, `.panel`), then delete their legacy rules. Templates do not change.
5. Only where markup must change (envelope art, `_pig_svg`, stamps, the tour popover) edit the partials. They are few and central: `tables/_envelope_art`, `_envelope_card`, `_pig_svg`, `_stamps`, `tours/_welcome`.
6. Add a **visual regression net** first: the existing `audit/core` screenshot set (about 50 screens) at 390 px in light and dark, diffed per phase.
7. When `legacy.css` is empty, delete it.

---

## 2. Accessibility

### 2.1 Contrast (computed from tokens)
| Pair | Light | Dark | Verdict |
|---|---|---|---|
| `--ink` on `--table` / `--sheet` | 12.6 / 15.0 | 13.2 / 11.5 | pass |
| `--ink-soft` on table / sheet | 6.7 / 8.0 | 8.1 / 7.0 | pass |
| `--accent` on table / sheet (text) | 4.98 / 5.92 | 9.8 / 8.6 | pass |
| `--accent-ink` on `--accent` | 6.28 | 9.41 | pass |
| `--neg` on sheet | 7.13 | 7.20 | pass |
| `--warn` on sheet | 7.31 | 8.17 | pass |
| **`--gold` focus ring on table / sheet / paper** (59) | **1.46 / 1.73 / 1.75** | 8.56 | **fail (critical)** in light |
| **`--line-strong` input border on sheet** (213) | **1.71** | **2.25** | **fail 1.4.11 (major)**: form fields have no perceivable boundary |
| `--line` on sheet | 1.31 | n/a | fine as a divider only |
| **`--ink` on `--paper` in dark** (`.coach-card` 1151) | 15+ | **1.09** | **fail (critical)** |
| **`--ok` #3E7D57** (scan-done 547, tour done 603, install-done 655) | 4.64 | **2.78** | **fail in dark (major)**, no dark value |
| **`#4F6B45`** (`.goal .note.ahead` 121, `.goalhint.ahead` 872, `.gi .d.got` 1103) | ~4.9 | **2.29–2.64** | **fail (major)** |
| **`#fff` on accent** `.th-count` 264, landing `.dev-n` 472 | 6.28 | **1.6** | **fail (major)** |
| `--kraft-d` as a border (`.iou`, `.bill-strip` 1056) | 3.13 | 4.12 | ok |
| `--stamp` on `--kraft` (`.overstamp` 137) | **2.30** | n/a | **fail (minor)**, "OVER" label |
| Disabled `.btn` at `opacity:.45` (211) | 2.72 | n/a | exempt, but reads as broken; use explicit disabled tokens |
| Landing kicker `--hand` #8A5A2B on bg | 4.66 | 8.2 | pass (barely) |
| Email `ink2` on card, button | 7.36, 7.29 | n/a | pass |

### 2.2 Focus
- `:focus-visible{outline:3px solid var(--gold)}` (`application.css:59`; `landing.css:48`). Invisible in light (above). Fix: `--focus: var(--text)` with `outline:2px solid var(--focus); outline-offset:2px; box-shadow:0 0 0 4px var(--bg)`, a two-tone ring that works on any surface and any accent.
- `.inp:focus-visible{outline:none}` (216) relies on `.inp:focus` (215): border turns accent plus a 22 % accent glow. The border meets 3:1, but the glow is about 1.3:1. Acceptable once the accent ring is solid; keep one system.
- Eight bespoke focus rules repeat the gold ring (274, 336, 340, 684, 723, 810, 839). They go away with a single base rule.
- `.tour-pop :focus-visible{outline:3px solid #2A2118}` (633) is the only correct ring, and it is a literal.
- `.agroup .ahead h3:focus{outline:none}` (772): programmatic focus lands there after a group delete (`arrange_controller.js:115`) with no visible indicator. Minor; use `:focus-visible` styling instead.
- Landing `.skip` exists (`landing/_nav.html.erb:3`). **The app layout has no skip link and no `<main>`.**

### 2.3 Headings and landmarks (app)
- `tables/show.html.erb`: no `<main>`, **no `<h1>`**. The household name is `<p class="hh">` and the balance is a `<div class="onhand">` (`tables/_header.html.erb:4-8`). The page's first heading is the tour card's `h2` or "Stamps". Fix: `<main id="main">` in `layouts/application.html.erb:33` around `yield`, and make "Demo family's table" an `h1` with the balance as a following `p`.
- Only 6 views contain `<main>`; `entries/index`, `bills/index`, `consents/show`, `funding_sources/index` and `memberships/index` have none. Put `<main>` once in the layout instead.
- Sheets get `h2` via `sheet(title:)` (`application_helper.rb:15`), but as page fallbacks they become `h1` (19). Good.
- Landing: landmarks and headings are good (one `h1`, ordered `h2`/`h3`; `measure2.json`).

### 2.4 Forms
- Unlabelled-input sweep on the landing: none. App forms use `label.f`. `.filters select` (376) has no visible label; verify `aria-label` in `entries/index`.
- `label.f{font-size:.85rem}` (212) at 13.6 px is small for a primary label on a phone; use `--fs-sm` at least 14 px.
- Placeholders at 85 % soft ink give 5.37:1. Good.

### 2.5 The bottom sheet (`layouts/application.html.erb:37-41`, `sheet_controller.js`)
| Requirement | State | Line |
|---|---|---|
| Accessible name | `aria-label="Sheet"`, the same for every sheet | layout 38 |
| `aria-modal` | present, but background is not `inert`, so virtual cursors read behind it | layout 38 |
| Initial focus | only if content has `[autofocus]`, after a 300 ms timeout | controller 254-255 |
| Focus trap | none | none |
| Return focus | none: `close()` empties the frame, so focus falls to `<body>` | controller 267-271 |
| Escape | yes, but on `window`, so it also fires under the welcome tour dialog | layout 37, controller 263 |
| Scroll lock | `documentElement.style.overflow = hidden` (iOS Safari ignores it on body scroll) | controller 252 |
| Close button | labelled "Close" | `application_helper.rb:14` |

**Fix:** render `<dialog class="sheet" aria-labelledby="sheet-title">` and call `showModal()` when the frame gets content. Remember `document.activeElement` before opening and restore it in the `close` event. Give `sheet(title:)` an `id: "sheet-title"`. The `veil` disappears in favour of `::backdrop`, and the native dialog brings the trap, `inert`, Escape and top layer. Animate with `@starting-style` plus `transition: display allow-discrete, overlay allow-discrete`, so no JS timers are needed.

The welcome tour (`welcome_controller.js:29`) already does its own trap and return focus (112-127). Good. It should also become a `<dialog>`.

### 2.6 Live regions, toasts and Turbo Streams
- `toast()` (`fx.js:15-22`) creates a fresh `div role=status` **with text already inside** and appends it. NVDA and VoiceOver often do not announce live regions inserted already filled. Fix: one persistent `<div id="toasts" role="status" aria-live="polite">` in the layout; insert a child into it on the next frame.
- Toasts stack at the same fixed position (`application.css:296`), so two arriving together (a stamp plus a partner toast) overlap. They also auto-dismiss in 3.2 s with no pause on hover or focus.
- Partner updates arrive as `broadcast_refresh_to` morphs (`household.rb:80`). Balance changes from a partner are **silent** for screen-reader users unless a `partner_toast` fires. That is acceptable if every broadcast carries one; make sure the toast is the announcement.
- Flash: `role=status` or `alert` (`application_helper.rb:59`). Good.
- Several in-sheet live regions already exist (cash-in, count, loans, scan). Good.

### 2.7 Confetti canvas (`layouts/application.html.erb:43`, `fx.js:67-89`)
- `aria-hidden="true"`, `pointer-events:none`. Good. It is skipped under reduced motion.
- `z-index:70` sits **under** the toast (80). Fine. But the canvas is resized on every `confetti()` call and never on viewport change, and it stays full-screen even when idle.
- It runs up to 260 frames of `save/rotate/restore` per particle, with up to 220 particles (`stream_actions.js:32`). On a cheap phone this costs dropped frames at exactly the moment of delight. Cap at about 80 particles with `devicePixelRatio` clamped to 2, or replace with a CSS or WAAPI burst of about 24 DOM nodes.

### 2.8 Reduced motion
- **The blanket rule** (`application.css:298`, `landing.css:455`) `*{animation:none!important;transition:none!important}`:
  - It removes non-vestibular feedback (colour, opacity) that reduced-motion users benefit from. Every state change becomes a hard cut, and the spinner (442) and dots (526) needed their own patches (444, 529).
  - Its `!important` blocks writing a gentler alternative (a crossfade instead of a slide) without another `!important`.
  - It does not cover WAAPI (`fx.js`) or `scrollTo({behavior:"smooth"})` (`coach_controller.js:19`, not guarded), the welcome scroll (guarded at 80), or View Transitions (future).
  - `envelope_open_controller.js` still plays flap and paper sounds with no visual (fine), while the flap animation is cut.
- **Fix:** motion tokens (`--dur-move`, `--dur-fade`), where reduced motion sets `--dur-move: 0.01ms` and keeps `--dur-fade` at about 120 ms. Add a user setting "Reduce motion" that sets `data-motion="reduce"` on `<html>`, used by both CSS and `fx.js`. Guard `coach_controller.js:19`.
- Landing: `.close-photo` drift (452) is correctly inside `no-preference`. `reveal_controller.js:8` arms only without reduced motion. Good.

### 2.9 Tap targets
- Most controls are 44 px or more by design (`.ibtn`, `.back`, `.del` 40, `.x`).
- Below 44 px:
  - `.del` 40×40 (282)
  - `.chip` min-height 40 (221)
  - `.iou .settle` / `.forgive` 40 (78-79)
  - `.rq-x` 36 (250)
  - `.g-x` **30×30** (261)
  - `.bills .bill-row .go` 40 (1041)
  - `.bills .bill-row .mini a`, `summary` and `.mini-form button` **32 px** (1044-1045)
  - `.gi .mini a` 32 (1112)
  - `.gi .tick` 34 (1106)
  - `.coach-card .btn.small` 36 (1163)
  - `.rq-item .btn.sm` 36 (249)
  - `.insight button` 40 (358)
  - `.split.repay .need .del` 40×36 (957)
- WCAG 2.5.8 (AA) needs 24 px, so these pass AA. On a design-award bar, and for one-thumb use on a bus, set `--tap: 44px` and use it.
- **The header is overloaded at 390 px.** `.top .icons` holds five 44 px buttons with `nowrap` (`_header.html.erb:22-28`; `application.css:558`), so the household name and balance squeeze into about 120 px. In `audit/core/table-light.png`, "Demo family's table" wraps over three lines and "$166.50 in envelopes" over two. **Major.** Move Mukando, Bills and Settings into a menu or the dock.

### 2.10 Zoom and text scaling
- Landing at 195 CSS px (equivalent to 200 % zoom on a 390 px phone) **scrolls horizontally** (scrollWidth 287); with root font-size 200 % it reaches 480 (`measure2.json`). Probable causes: the `.btn` `white-space:nowrap` (landing 54) on "Get Dura on your phone", the nav `.btn-sm`, and `.duet` with its fixed `translateY` phones. Fix: allow CTA labels to wrap, and stack `.duet` below 360 px. **Major (WCAG 1.4.10).**
- App: all sizes are rem-based, so they scale. The fixed-px places that will clip at 200 %: `.split input{width:96px}` (229), `.scan-line` `grid-template-columns:1fr 96px 44px` (561), `.debt-controls .extra-amount{width:120px}` (918), `.tsp` 64×44 (726), `.dock` buttons (labels plus icons in one row of three). The envelope `.label` uses `-webkit-line-clamp:2` (107), so long names at 200 % are cut. That is acceptable only with the `aria-label` on the slot (`_envelope_card.html.erb:5`), which is present.
- I could not run the signed-in 200 % pass because the server stopped. Rerun `sysaudit.mjs` (the zoom block) once it is back up.

### 2.11 The `icon` helper (`app/helpers/icon_helper.rb:7-12`)
- Decorative by default (`aria-hidden`, `focusable=false`). With `label:` it uses `role="img" aria-label`. Good.
- **Faults:**
  - (a) Icon-only buttons rely on the *button's* `aria-label`, which most do (`_header.html.erb:23-27`). But `button_to icon("x")` in `tables/show.html.erb:27` passes `aria:` to the **form**, not the button: `button_to`'s `aria:` option applies to the button, while `form:` takes the form attributes. Verify in the DOM. *Minor.*
  - (b) `svg.sub("<svg ", …)` will produce a duplicate `class` if a vendored SVG ever carries one. None do today.
  - (c) No `width` and `height` attributes, so before CSS loads (slow 3G) the 256-unit viewBox SVGs render at 300×150 default size. **Major on 3G:** a flash of giant icons. Add `width="1em" height="1em"` in the helper.
- **Sound toggle** (`_header.html.erb:23` plus `sound_controller.js:84-86`) flips `aria-label` between "Sound on" and "Sound off" while also setting `aria-pressed`. Screen readers then announce "Sound off, toggle button, pressed", a double negative. Keep a fixed label ("Sound") and let `aria-pressed` carry the state.

---

## 3. Motion and sound code

### 3.1 Effects that exist
| Effect | Where | Trigger | Tech | Notes |
|---|---|---|---|---|
| Fly a bill to an envelope | `fx.js:24-41` | server effect script after spend, move or cash-in (`flash[:effects]` → `turbo_stream_action_tag "effects"`, layout 44-46) | WAAPI transform plus opacity | Composited. Reads `getBoundingClientRect` **before** Turbo has morphed, so the target rect can be stale. `left/top` set once (fine). |
| Coin drop into the pig | `fx.js:48-65` | effect `coins` | WAAPI, 5 DOM nodes | Uses `rotateY`, a 3D transform; OK. |
| Pig wobble | `fx.js:43-46` | pig tap and coins | class toggle with a **forced reflow** (`void el.offsetWidth`) | Restart via `el.getAnimations()` or WAAPI instead. |
| Confetti | `fx.js:67-89` | stamp, milestone, sticker | Canvas 2D rAF | See 2.7. Hard-coded colours. |
| Toast | `fx.js:15-22` | everywhere | CSS `animation:up` | See 2.6. |
| Envelope flap open | `envelope_open_controller.js` plus CSS 102-105 | sheet connect, then 260 ms delay | CSS `rotateX(178deg)` with `preserve-3d` and `clip-path` | **`clip-path` plus 3D plus `z-index` switching in a transition is not reliably composited**; costly on low-end GPUs. |
| Sheet slide-up | CSS 196-197 | veil `display:flex` | keyframes | No exit animation: the sheet vanishes on close. |
| Sticker slap | CSS 622-623 | `sticker_controller.js` | keyframes, overshoot bezier | Nice. |
| Tour spotlight | CSS 571 plus `welcome_controller.js:88-110` | step change | **transitions `left/top/width/height`** | Layout properties, so layout runs every frame. Use `transform` plus `clip-path: inset()` or a `scale` on the hole. |
| Tour progress bar | CSS 598 | stream reload | transitions `width` | Use `scale`. |
| Busy spinner, sheen | CSS 440-443 | `aria-busy` forms | keyframes on `background-position` | `background-position` is a paint, not composited. |
| Dots | CSS 526-528 | scan waiting | keyframes, transform plus opacity | Good. |
| Arrange drag | `arrange_controller.js` plus SortableJS | drag | Sortable's own transform animation | `still` honours reduced motion (17). |
| Landing reveal and rise | `landing.css:442-454`, `reveal_controller.js` | IntersectionObserver | opacity plus transform | Good. |
| Landing nav border | `landing.css:74-76` | scroll-driven animation | good |  |
| Landing photo drift | `landing.css:452-453` | `animation-timeline:view()` | transform | Good. |

**Quality:** the motion is charming but ad hoc. There are 7 easing curves (`cubic-bezier(.2,.8,.2,1)`, `(.2,.9,.3,1)`, `(.2,.9,.3,1.2)`, `(.5,0,.3,1)`, `(.2,1.4,.4,1)`, `(.3,.7,.4,1)`, `(.5,0,.8,.6)`) and 10 durations, with no shared vocabulary. Timings are scattered `setTimeout`s (700 ms in `stream_actions.js:23`, 800 ms at 29, 250 ms in `sticker_controller.js:17`, 260 and 350 ms in `envelope_open`) that are not tied to animation `finished` promises.

### 3.2 Jank risks
- Non-composited transitions: `.tour-hole` geometry (571), `.tour-bar span` width (598), the sheen `background-position` (440), the flap `clip-path` plus `z-index` (103), and `.btn` `background-color` on every button (fine; colour is cheap).
- `backdrop-filter:blur(3px)` on the full-screen veil (194) and `blur(14px)` on the landing nav (73). Blur over a scrolling page is the single most expensive effect on Mali/Adreno low-end GPUs. Drop it on the veil (a flat scrim fits the new brand) and keep the nav blur only under `@media (min-resolution:2dppx) and (hover:hover)`, or remove it.
- `filter:brightness()` on every paper object in dark mode (484-487, 711): rasterises a layer per element across the whole table.
- `background-attachment:fixed` on body (51): forces a repaint of the whole background on scroll on Android Chrome. **Major on low-end.** The new flat background removes it.
- Layout reads: `fx.js:12`, `welcome_controller.js:77, 98, 103` read then write; acceptable at that frequency. `expand_controller.js:31` measures `scrollWidth` per row on connect: on `/entries` with many rows that is N forced layouts. Batch it in one `requestAnimationFrame`, or use one `ResizeObserver`.

### 3.3 Turbo morph and view-transition readiness
- Morph refresh is on (`application.html.erb:21`), but there is **no** `<meta name="view-transition" content="same-origin">` and no `view-transition-name` anywhere.
- Morph replaces attributes, which can **restart CSS animations** on morphed nodes, for example `.panel` `animation:up` when the frame morphs. `tgroups_controller.js:26-28` already shows the team knows about `turbo:before-morph-attribute`.
- Stream effects run on `setTimeout` independent of morph completion, so `flyBill` can measure pre-morph rects. Fix: wait for `turbo:morph` (Turbo 8 fires `turbo:morph` and `turbo:morph-element`) or `document.startViewTransition().finished`.
- **Proposal:**
  - Add `<meta name="view-transition" content="same-origin">`. Turbo 8 then wraps page visits in `startViewTransition` and handles morph refreshes.
  - Give stable names: `.onhand {view-transition-name: balance}`, each envelope card `style="view-transition-name: env-<%= id %>"` (unique per page), `.dock {view-transition-name: dock}` (the dock stays still across pages), and the page title.
  - Default `::view-transition-old/new(root)` gets a 140 ms fade.
  - Envelope to sheet becomes a **shared-element transition** (card to sheet header), replacing the fly-bill trick for navigation.
  - Under `prefers-reduced-motion` (or `data-motion=reduce`), `::view-transition-group(*){animation-duration:0s}`.
- **FLIP for reorder:** the table re-orders on morph after an arrange or a partner change. With unique `view-transition-name`s per card, the browser does FLIP for free on same-document transitions (`document.startViewTransition(() => Turbo.morph…)`). For Sortable (arrange), set `animation: 0` and do your own FLIP with `el.animate` on the `transform` delta, so it shares the spring curve.

### 3.4 What a motion system should look like here
```css
@layer tokens{
  :root{
    --dur-instant:80ms; --dur-fast:140ms; --dur-base:220ms; --dur-slow:360ms; --dur-deliberate:600ms;
    --ease-out:cubic-bezier(.2,.8,.2,1);
    --ease-in-out:cubic-bezier(.65,0,.35,1);
    --ease-spring:linear(0, .009, .035 2.1%, .141 4.4%, .723 12.9%, .938 16.7%, 1.017 20.5%, 1.043 24.5%, 1.035 28.4%, 1.007 41%, .998 50.2%, 1);   /* stiff, small overshoot */
    --ease-bounce:linear(0, .063, .25 18.2%, 1 36.4%, .813 45.5%, .75, .813 63.6%, 1 72.7%, .938 81.8%, 1);
  }
  @media (prefers-reduced-motion:reduce){ :root{ --dur-slow:0.01ms; --dur-deliberate:0.01ms; --ease-spring:linear(0,1); --ease-bounce:linear(0,1) } }
  [data-motion=reduce]{ /* same */ }
}
```
- One JS mirror, `lib/motion.js`. It reads the same custom properties through `getComputedStyle` (so CSS stays the single source) and exports `animate(el, keyframes, {dur:"base", ease:"spring"})`, which resolves to WAAPI and returns `.finished`. `fx.js` uses it, and `reduced()` comes from `data-motion` or the media query.
- Choreography: sequence with `await anim.finished`, not `setTimeout`. Effects scripts from the server keep their `[kind, delay]` contract, but delays become token names.
- The new flat, geometric brand asks for **crisp** motion: 140-220 ms, `--ease-out` for UI, `--ease-spring` only for "money moved" moments (the balance digits tick, the envelope fills, the sheet arrives). Drop paper physics (rotate tilts, wobble), or keep one signature moment (the money "drop") and make it very good.
- Number roll for the balance: `@property --n { syntax:'<integer>'; inherits:false; initial-value:0 }` with `counter-reset`. Cheap, and compositor-adjacent.

### 3.5 Sound: the current synth (`controllers/sound_controller.js`)
- Pure oscillator and noise synthesis, 9 sounds (`SFX`, 39-49): coin, coins, paper, flap, chaching, oink, thud, fanfare, tick. Each call **allocates new nodes connected straight to `destination`** (23, 35).
  - No master gain, no compressor, no limiter. Overlapping cues (fanfare plus confetti plus a partner toast) can clip.
  - `noise()` allocates a new `AudioBuffer` and fills it with `Math.random` on **every** call (30-31). That is main-thread work at the moment of interaction; pre-render once.
  - `square` and `sawtooth` waves at fixed volumes are harsh on phone speakers.
- **Unlock:** `ac()` is created on the first `pointerdown` (60), and `AC.resume()` is called on every `tone()`. On iOS the context must be resumed *inside* a gesture handler. Effects arrive from server streams *after* the gesture, so the first cha-ching after a navigation can be silent on iOS. Fix: resume on every `pointerdown` and `keydown` (cheap), not once.
- **Preference:** `enabled` is read **once at module load** from `<meta name="sound-enabled">` (6). With Turbo navigation the meta is not re-read, and a change made on another device or tab is not picked up. The toggle's `fetch` (76) has no error handling: if it fails, the UI says on and the server says off.
- The sound toggle lives in the table header only (`_header.html.erb:23`). There is no volume control.
- No haptics (`navigator.vibrate` absent everywhere).

### 3.6 Sound architecture proposal
```
lib/audio/engine.js
  ctx (lazy) → master GainNode (user volume 0–1, persisted)
             → DynamicsCompressorNode (threshold -18dB, ratio 4, knee 6, attack .003, release .15)
             → destination
  unlock(): resume on every pointerdown/keydown/touchend (passive), plus play a 1-sample silent buffer once on iOS
  buses: ui (0.6), money (0.9), celebrate (0.8) – per-category GainNodes under master
  voices: Map<name, Voice>; Voice = { buffers[] (decoded once), gain, pan, pitchJitter ±2%, maxPolyphony 3, cooldownMs }
  play(name, {at, volume}) → respects enabled, reduced-sound, document.hidden, polyphony and cooldown
lib/audio/sounds.js    the designed set (8–10 cues), files under app/assets/audio/*.ogg (+ .m4a for Safari < 17),
                       each 0.1–0.6s, -16 LUFS, mono, ≤ 12 KB; decoded lazily after first unlock, cached by the SW (/assets/ is cache-first)
lib/haptics.js         navigator.vibrate patterns per cue (tick: 8, success: [12,40,18], warn: [30,60,30]); off when the setting is off or on iOS (no API)
```
- **Designed cue set** mapped to today's triggers: `tap` (tick), `money-in` (coin / coins), `money-out` (chaching), `move` (paper / flap), `open` (flap), `success` (fanfare, shortened), `milestone`, `error`, `partner` (a soft, distinct cue for "your partner spent"; today there is none, and that is the product's core story).
- **Settings:** replace the boolean `users.sound_enabled` with `sound: off | quiet | on` and `haptics: bool`. Render them as `<meta>`s and **re-read on `turbo:load`** (or keep them on `<html data-sound>`, which morph preserves). Put the toggle in Settings, keep a quick toggle in the header, and handle the PATCH error by reverting.
- Respect `prefers-reduced-motion` for haptics (vibration is motion). Mute when `document.visibilityState === "hidden"` (streams arrive in the background).
- The Web Audio synth can stay as the **fallback** while files load, but route it through the same master and compressor.

---

## 4. Landing page and public pages

Screenshots: `landing-390-{light,dark}.png`, `landing-1440-{light,dark}.png`, and `-fold` variants.

### 4.1 First impression and hierarchy
- **Phone fold** (`landing-390-light-fold.png`): kicker in Kalam, then a 3-line h1, a 5-line lede and two full-width CTAs. **The product is not visible above the fold**; the hero photo starts at about 590 CSS px. For an app whose USP is "both of you see the same numbers", lead with the app (a phone screen of the table) or the shared-balance idea, not a stock-style photo. *Major (conversion).*
- Desktop (`landing-1440-dark-fold.png`): the classic two-column split is well composed. The "Groceries $89.50 left" paper note is the only hint of product. The CTA pair is "Get Dura on your phone" (primary) and "Start your table" (ghost); nav also has "Get Dura". **Three install CTAs and the sign-up is secondary.** Decide the primary action. On a PWA the honest primary is "Start your table" (sign-up), and install follows.
- **The story is buried:** "Named for the granary every family shared" is section 4 (`landing/show.html.erb:106-120`). It is the most distinctive brand asset: a Zimbabwean granary, shared, and a heavy lowercase "dura" wordmark. Lift a one-line version into the hero or directly under it.
- The page is long: 13 sections, ending with a closing band (`show.html.erb:372`). The "Developers" (331) and "Guides teaser" (351) sections dilute a consumer page. Move developers to the footer and `/developers`.

### 4.2 Imagery
- All photography is the warm wooden-table look: hero, granary, evening. The new flat, geometric direction needs new art: a graphic granary mark, product screens on flat colour fields, and a geometric illustration system. The photos would clash with a near-black and off-white base.
- Product screenshots are pre-rendered images (`app-*-780.webp`, `ui-*`), light and dark, with the old UI. **All of them** must be re-shot after the redesign; the manifest `screenshots` (`pwa/manifest.json.erb:39-43`) uses them too.
- Responsive images are well built (`landing_helper.rb:4-16`: AVIF plus WebP, `sizes`, dark variants, `fetchpriority=high` on the hero).

### 4.3 Performance (landing)
| Item | Value | Note |
|---|---|---|
| HTML | 60 KB raw | Fine with gzip |
| CSS | `landing.css` 37.7 KB raw / 9.4 KB gzip, render-blocking | Includes guides, developers and legal styles not used on `/`. Split it. |
| JS | **45 modulepreloads, 329 KB raw / ~103 KB gzip** | Landing needs `install` and `reveal` only. `javascript_importmap_tags` preloads every pin. Use a `landing` entry point (`pin "landing"`) and `javascript_importmap_tags "landing"`, and mark app pins `preload: false`. **Major.** |
| Fonts | Bricolage 76 KB preloaded plus Kalam 700 24 KB (kicker, above the fold) | The FOUT on the kicker is visible. New brand: one variable font, subset Latin, about 30 KB, plus `size-adjust` fallback metrics. |
| LCP | the `h1` text on phone (the hero image sits below the fold), the hero image on desktop | The hero `<picture>` is eager plus high priority even on phone where it is below the fold. Use `fetchpriority=high` only at ≥ 900 px through `media`, or accept it. |
| Image weights | `granary-1264.avif` 141 KB / `webp` 288 KB is the heaviest; app screens 15-60 KB AVIF | Re-export the granary at quality 45, or replace it with a graphic. |
| `public/videos` | 23 MB (two MP4s plus a poster) | Not on the landing, but served from the Rails host; move to object storage or a CDN. |
| `backdrop-filter` nav, `background-image` grain | | Paint cost while scrolling. |

### 4.4 SEO and social (`layouts/landing.html.erb`)
- Good: title, description, canonical, `robots index`, OG/Twitter with sizes and alt, `llms.txt` alternate, JSON-LD (`seo_helper.rb`), `og:locale en_GB`.
- Faults:
  - **`theme-color` #EEF0E8 / #0F1713 (61-62)** belongs to an older "bone + forest" palette and does not match `landing.css` `--bg` #EEE4D3 / #2B211A. *Minor; the browser chrome tint is visibly off.*
  - `og:image` is the same `landing/og.jpg` for every guide (`guides/show.html.erb:19`, `seo_helper.rb:29`). Generate per-guide OG cards (a simple server-rendered SVG to PNG, or a static set) in the new brand.
  - OG alt text describes "a kitchen table at night" (32, 38). Rewrite it with the new art.
  - No `<meta name="twitter:site">`. No `apple-touch-startup-image` splash screens for iOS (the PWA launches to a white flash).

### 4.5 Public error pages and offline page
- `public/400.html`, `404.html`, `406-unsupported-browser.html`, `422.html`, `500.html`: **the stock Rails 8 templates**, with the red Rails logo and "If you're the application owner check the logs" (`pub-404.png`). None mention Dura. **Major.** Rebuild them as static HTML with inline brand tokens, the wordmark and a way home. The 406 page in particular should tell Zimbabwean users on old Android browsers what to do (update Chrome).
- `public/offline.html`: branded, light and dark, with its own token copy (13-14) and a CSS envelope (20-23). It hard-codes `#C2402D` (23) and uses a system font (17). Rebuild it with the new tokens and an inline SVG wordmark (no font request when offline).
- Sign-in (`pub-signin.png`) uses `.auth .brand` in Kalam rotated -1.5° (`application.css:343, 482`), a tape strip (481) and a notebook card. It is part of the rebrand surface.

---

## 5. PWA and brand assets: the rebrand checklist

| # | Asset / surface | Path | Today |
|---|---|---|---|
| 1 | Web manifest name, short name, description | `app/views/pwa/manifest.json.erb:3-5` | "Dura" |
| 2 | Manifest `background_color`, `theme_color` | same, 12-13 | #EEE4D3 |
| 3 | Manifest icons (any 192/512, maskable 192/512, SVG) | `public/icon-192.png`, `icon-512.png`, `icon-maskable-192.png`, `icon-maskable-512.png`, `icon.svg` | old mark |
| 4 | Generic icon | `public/icon.png` | old mark |
| 5 | Shortcut icons | `public/shortcut-scan.png`, `shortcut-cash-in.png`, `shortcut-coach.png` (manifest 25-27) | old style |
| 6 | Manifest screenshots | `app/assets/images/landing/app-rudo-toast-780.webp`, `app-review-light-780.webp`, `app-tendai-spend-780.webp` (manifest 39-43) | old UI |
| 7 | Favicons | `public/favicon-48.png`, `public/icon.svg` via `app/views/shared/_app_icons.html.erb:3-4` | |
| 8 | Apple touch icon | `public/apple-touch-icon.png` (`_app_icons.html.erb:5`) | |
| 9 | iOS splash screens | none | **add** |
| 10 | `theme-color` (app) | `app/views/layouts/application.html.erb:12-13` | #EEE4D3 / #2B211A; make per-user |
| 11 | `theme-color` (landing) | `app/views/layouts/landing.html.erb:61-62` | #EEF0E8 / #0F1713 (stale) |
| 12 | `theme-color` (offline) | `public/offline.html:9-10` | |
| 13 | `apple-mobile-web-app-status-bar-style` | `layouts/application.html.erb:8` | `default`; consider `black-translucent` with the new near-black |
| 14 | App titles | `layouts/application.html.erb:4,7,9`, `landing.html.erb:53,64-65` | "Dura" |
| 15 | Service worker cache version and icon regex | `app/views/pwa/service-worker.js:14, 58` | **bump VERSION**; rename icon files (for example `icon-2027-192.png`) or remove them from cache-first |
| 16 | Push notification icon and badge | `service-worker.js:117-118` | badge must be a **monochrome alpha** PNG (`/badge-96.png`) |
| 17 | In-app install card icon | `app/views/shared/_install.html.erb:16` (`/icon-192.png`) | |
| 18 | Landing nav mark (glyph = Phosphor "money" icon in an accent square, plus the word "Dura") | `app/views/landing/_nav.html.erb:7-10`, `landing.css:78-81` | replace with the lowercase wordmark SVG |
| 19 | Landing footer mark | `app/views/landing/_footer.html.erb` | |
| 20 | Auth "brand" heading (Kalam, rotated) | `.auth .brand` `application.css:343,482`; sessions, registrations, passwords, joins and visa views | |
| 21 | OG and Twitter image | `app/assets/images/landing/og.jpg` (`landing.html.erb:76,85`; `seo_helper.rb:29`; `guides/show.html.erb:19`) | |
| 22 | OG alt text | `landing.html.erb:80, 86` | "kitchen table…" |
| 23 | Landing photography | `app/assets/images/landing/{hero,granary,evening}-*.{avif,webp}` | |
| 24 | Landing product screens | `app/assets/images/landing/app-*`, `ui-*` (light and dark) | re-shoot |
| 25 | Email wordmark image | `public/email/mark.png` (`layouts/mailer.html.erb:49`) | |
| 26 | Email webfont | `public/email/bricolage.woff2` (`mailer.html.erb:14`) | replace with the new font |
| 27 | Email update images | `public/email/updates/2026-10/*` (`announcements_mailer/product_update_2026_10.html.erb`) | historical; leave as is |
| 28 | Product video | `public/videos/2026-10-borrow-save-together/*` | old UI |
| 29 | Recap share card (canvas) | `app/javascript/controllers/recap_controller.js` (tokens 11-25; Kalam and Bricolage) | branded output people post publicly |
| 30 | Pig illustration | `app/views/tables/_pig_svg.html.erb` | |
| 31 | Envelope art and palette | `app/views/tables/_envelope_art.html.erb`, `app/models/envelope.rb:3-4` (DB hex) | data migration |
| 32 | Stamps / stickers | `app/views/tables/_stamps.html.erb`, `.sticker` CSS 617-624 | |
| 33 | Confetti colours | `app/javascript/lib/fx.js:83-84` | |
| 34 | Fonts | `app/assets/fonts/bricolage-grotesque-400-800.woff2`, `kalam-400.woff2`, `kalam-700.woff2` (plus OFL texts); preload in both layouts at line 26 and line 90 | |
| 35 | Error pages | `public/400.html`, `404.html`, `406-unsupported-browser.html`, `422.html`, `500.html` | stock Rails |
| 36 | Offline page | `public/offline.html` | |
| 37 | `llms.txt` | `app/views/seo/llms.text.erb` | copy |
| 38 | JSON-LD organisation, logo | `app/helpers/seo_helper.rb` | logo URL |
| 39 | Sitemap | `app/views/seo/sitemap.xml.erb` | no change |
| 40 | Prototype | `envelopes.html` (repo root): "Kitchen Table" title (6), localStorage key (248) | delete or archive |

**"Kitchen Table" against "Dura" in copy:**
- User-facing:
  - The export filenames `kitchen-table-<stamp>.csv/.json` (`app/controllers/exports_controller.rb:13-14`). *Major: users see this.* Rename to `dura-<stamp>.csv`.
  - The tour copy "Dura works like envelopes of cash on the kitchen table" (`tours/_welcome.html.erb:8`) is metaphor, not name; revisit it with the new voice.
- Internal only:
  - `README.md:1` "Kitchen Table (Dura)"
  - `PRD.md:11`
  - CSS comments `application.css:7`, `landing.css:1,7`
  - seed user `demo@kitchentable.test` (`db/seeds.rb:4,10`)
  - test driver `:kitchen_table_cuprite` and `test/system/kitchen_table_test.rb`
- "Table" as a product noun appears in about 150 view lines ("your table", "Start your table", "Learn the table"). Decide whether "table" survives the rebrand; if the brand is the granary, "your dura" or "the granary" may replace it. That is a copy decision with a big surface (`grep -rn "table" app/views`).
- "A Muchiround product." appears in the email footer (`mailer.html.erb:83`). Decide whether the parent brand shows anywhere else (landing footer).

---

## 6. Email

**How it is built:**
- `app/views/layouts/mailer.html.erb` plus `app/helpers/email_helper.rb`.
- A table layout with inline styles. The 560 px card has a 24 px radius.
- Header: `mark.png` (36 px, radius 10) plus "Dura" set in Bricolage 800.
- Dark mode via a `<style>` block with `prefers-color-scheme` on `em-*` classes (23-31).
- Preheader hack (37-39), and a webfont loaded from `public/email/bricolage.woff2`.

**Faults and what must change:**
1. **A separate palette** ("bone + forest" #EEF0E8, #2F5A3A, `email_helper.rb:8-11`; dark #0F1713 / #9CCFA6 at `mailer.html.erb:23-31`). It is a third brand. Generate `EmailHelper::C` from the same primitive values as the CSS: a small Ruby `Brand::Tokens` constant that both `email_helper.rb` and a generated `tokens/primitives.css` are written from (a rake task writes the CSS; no build at request time). *Major.*
2. **Per-user accent in email:** do **not** follow the user's accent. Emails go to whole households and are forwarded; use the brand default.
3. Header mark is a **raster PNG** (`public/email/mark.png`). Ship a 2x PNG (72 px for a 36 px slot) of the new wordmark, with `alt="dura"`; today `alt=""` (49) means image-off clients show nothing, and the text "Dura" next to it then carries the name. With a wordmark image, keep the live text as a fallback or use alt text.
4. The webfont loads from the app host (`mailer.html.erb:14`). That is fine for Apple Mail, ignored by Gmail. Make sure the fallback stack (`EmailHelper::FONT`) resembles the new face: a geometric fallback such as `'Avenir Next', 'Century Gothic', Futura, Arial`.
5. `digests_mailer/weekly.html.erb:45` uses inline `#A3402F` and `c[:hand]`. Move these to `C[:danger]` and `C[:warning]`.
6. The `email_note` kraft bar (`email_helper.rb:48-56`) is skeuomorphic. Replace it with a flat accent rule or a tinted panel.
7. Button: a 999 px pill (`email_helper.rb:33-35`). Align it with the new button radius. Outlook ignores the radius anyway.
8. The footer (63-84) is good structurally (unsubscribe for news, legal links). Update the tagline "a shared cash envelope budget" with the new positioning line.
9. Text versions (`*.text.erb`, `layouts/mailer.text.erb`) are fine; only the brand name and tagline change.
10. Ten mailers to re-check visually: announcements, bill_reminders, consents, digests, invitations, magic_links, mukando, passwords, receipts, visa (`app/views/*_mailer/`). Set up mailer previews in light and dark for review.

---

## 7. Performance on a cheap Android phone over 3G

Assume about 400 kbps down, 400 ms RTT, a 4-core A53 and a Mali-G52.

| Finding | Where | Severity | Fix |
|---|---|---|---|
| **All 45 JS modules modulepreloaded on every page** (329 KB raw, ~103 KB gzip; about 2 s on 3G before Stimulus connects) | `config/importmap.rb:7-9`, `controllers/index.js:3-4` | major | `lazyLoadControllersFrom("controllers", application)` (stimulus-loading supports it); `pin_all_from … preload: false` for feature controllers; keep `sheet`, `sound` and `expand` eager. Pin `sortablejs` and `activestorage` with `preload: false`. |
| One 92 KB app stylesheet blocks rendering on every page | `layouts/application.html.erb:28` | major | Split into layers (§1.8). The skeuomorphic decoration (gradients, textures, stamps, envelopes) is about 30 % of the bytes and goes away. |
| 124 KB fonts (Bricolage variable 76 KB, not subset; Kalam 400 and 700) | `application.css:3-5` | major | One subset variable WOFF2 (Latin plus the currency symbols in use), under about 35 KB, `font-display: swap` with metric-matched fallbacks (`size-adjust`, `ascent-override`) so the swap does not shift layout; preload only that one. |
| Preload uses `asset_path` with `crossorigin` | layouts 26 / 90 | ok | Keep. |
| `background-attachment:fixed` and a four-layer gradient body background | `application.css:46-51` | major (scroll jank) | Flat `--bg`. |
| `backdrop-filter` on the veil | `application.css:194` | major (sheet-open jank) | Solid scrim. |
| `filter` on paper objects in dark | 484-487, 711 | minor | Proper dark tokens. |
| Icons are inline SVG with no width or height attributes | `icon_helper.rb:9-11` | major on slow CSS | Add `width="1em" height="1em"`. |
| `expand_controller` measures every entry row | `expand_controller.js:10-12, 31` | minor | One `ResizeObserver` or a batched rAF. |
| Confetti canvas at full DPR, up to 220 particles | `fx.js:71-72`, `stream_actions.js:32` | minor | Clamp DPR to 2 and particles to about 80. |
| Synth `noise()` allocates a buffer per call | `sound_controller.js:30-31` | minor | Pre-render. |
| Turbo morph on every partner change re-renders the whole table | `household.rb:80` | minor | Fine on small tables; with view transitions keep names unique so the morph diff stays small. |
| Service worker: no runtime cache for `/` (by design, private data), offline page precached | `service-worker.js` | ok | Keep. Add `/assets/` font and core CSS to the install precache so the second visit is instant. |
| Compression | Thruster in `Dockerfile:79` | ok | Thruster gzips; confirm brotli for CSS and JS. |
| `public/videos` 23 MB from the app host | | minor | Move to a CDN. |

**Budget to set for the redesign (first visit, phone, gzip):** HTML ≤ 20 KB, CSS ≤ 25 KB, JS on the critical path ≤ 45 KB (Turbo 30 KB plus Stimulus 11 KB plus about 4 KB core controllers), fonts ≤ 40 KB, LCP under 2.5 s on "Slow 4G" in Lighthouse and under 4 s on 3G.

---

## Appendix A: quick-reference fix list by file

- `app/assets/stylesheets/application.css`
  - 6-43: replace with layered tokens (§1.7) plus legacy aliases.
  - 46-51: flat background.
  - 59: two-tone focus ring.
  - 194: scrim, no blur.
  - 196: `<dialog>` with entry and exit transitions.
  - 207-216: buttons and inputs, with a ≥ 3:1 border token.
  - 264: `color:var(--on-brand)`.
  - 298: motion tokens instead of the kill switch.
  - 470, 484-487, 711-712: delete (dead or replaced).
  - 571, 598: transform-based.
  - 582, 586: brand tokens.
  - 121, 872, 1103: `--success`.
  - 1151: `color:var(--on-paper)`, or drop paper.
  - 287, 290, 297: delete (dead).
  - 404 / 665: one `.sr-only`.
  - 887 / 965: one pill.
  - 1036-1045 / 1081-1087: one row component.
- `app/assets/stylesheets/landing.css`: 6-30 share tokens; 133-161 share the envelope component; 455 motion tokens; 472 `--on-brand`; 54 allow CTA wrapping.
- `app/views/layouts/application.html.erb`: add `<main id="main">`, a skip link, `data-appearance`, a brand-hue style, the view-transition meta, a persistent toast region and `<dialog>` for the sheet; set `theme-color` from the user.
- `app/views/layouts/landing.html.erb:61-62`: fix `theme-color`; switch to the landing JS entry.
- `app/javascript/controllers/sheet_controller.js`: `showModal`, return focus, `aria-labelledby`.
- `app/javascript/controllers/sound_controller.js`: master gain, compressor, re-read the preference on `turbo:load`, revert on PATCH failure, a fixed label with `aria-pressed`.
- `app/javascript/lib/fx.js`: toasts into a persistent live region, stacking and pause; motion tokens; wait for morph before measuring.
- `app/javascript/controllers/coach_controller.js:19`: guard smooth scroll.
- `app/helpers/icon_helper.rb:9`: add width and height.
- `app/helpers/email_helper.rb:8-11`, `app/views/layouts/mailer.html.erb:23-31`: shared brand tokens.
- `app/models/envelope.rb:3-4`: palette keys plus a data migration.
- `app/views/pwa/service-worker.js:14, 58, 117-118`: version bump, renamed icons, monochrome badge.
- `app/controllers/exports_controller.rb:13-14`: `dura-` filenames.
- `public/*.html`: branded error pages.
