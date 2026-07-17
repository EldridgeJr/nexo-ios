# Handoff: Nexo PnL Share Card (Stock Options)

## Overview
A shareable profit/loss card for a stock-**options** position in the **Nexo** app
(personal market terminal, "Financial Futurism" design language). The card renders a
single open option position as a social-shareable image in two formats:

- **9:16** (1080×1920): primary, for Story / social sharing
- **4:3** (1200×900): compact, for in-app sharing

Each format renders in two sentiment states, driven purely by the numbers:
- **Profit** → chartreuse accent `#e3f70c`
- **Loss** → coral accent `#ff7351`

## About the Design Files
The files in this bundle are **design references created in HTML/React (JSX via in-browser Babel)**:
a working prototype that shows the intended look and behavior. They are **not** meant to be
shipped as-is. The task is to **recreate this card in your target codebase** using its
established environment and patterns (React, Vue, SwiftUI, native canvas, server-side image
render, etc.). If image export is the end goal (e.g. generating a PNG to share), implement it
with whatever your stack uses for rendering (HTML-to-canvas, Satori/og-image, native drawing…).

The prototype's `design-canvas.jsx` / `tweaks-panel.jsx` are **scaffolding only** (a comparison
canvas + live tweak panel for design review); ignore them for production. The actual design
lives in **`pnl-card.jsx`**.

## Fidelity
**High-fidelity.** Final colors, typography, spacing, radii, and the abstract background
treatment are all specified below and in `pnl-card.jsx`. Recreate pixel-faithfully using your
codebase's component + token system.

---

## Component API (what to recreate)

A single component renders everything from a data object; sentiment is derived, not passed.

```
PnLCard({
  variant,   // visual treatment; only "kinetic" is used in the final (see below)
  format,    // "9x16" (default) | "4x3"
  data,      // see shape below
  glow,      // number, accent glow multiplier (default 1; ~1.15 looks good)
  bgImage,   // boolean; show a custom background photo behind a legibility overlay
})

data = {
  ticker:     "NVDA",          // underlying symbol
  optionType: "CALL",          // "CALL" | "PUT"
  strike:     250,             // strike price in $
  expiry:     "DEC 19, 2026",  // expiration label (free text)
  contracts:  25,              // number of contracts
  period:     "May 2026",      // timeframe label (free text)
  date:       "MAY 31, 2026",  // footer date (free text)
  username:   "Thomas Berger", // footer name
  entry:      103170,          // premium paid / cost basis ($)
  value:      220700,          // current position value ($)
}
```

Derived:
```
pnl      = data.value - data.entry          // signed $ P&L
pct      = (pnl / data.entry) * 100         // signed % P&L
positive = pnl >= 0
accent   = positive ? "#e3f70c" : "#ff7351"
```

Number formatting:
- **Percent:** `+113.89%` / `−47.92%`: 2 decimals, leading `+`/`−` (use U+2212 minus `−`), tabular figures.
- **USD compact:** `$220.7K` (≥1000 → one decimal + `K`, drop trailing `.0`; <1000 → full `$1,234`).
- **Signed USD:** `+$117.5K` / `−$49.4K`. The whole token must be `white-space: nowrap` (U+2212 is breakable).

---

## Final variant: "Kinetic Architect" (the chosen design)

The final card uses **only** the `kinetic` variant. (The prototype also contains `terminal`
and `aura` variants, not used; safe to ignore/drop.)

### 9:16 layout (1080×1920), top → bottom
Outer padding: **80px** all sides. Background is near-black with a sentiment glow + abstract
geometry (see "Background" below). Vertical flex column.

1. **Contract chip** (top, horizontally centered, single row, wraps if needed):
   `[CALL pill]  NVDA · $250 STRIKE · EXP. DEC 19, 2026 · 25× CONTRACTS`
   - The **Call/Put pill**: bg `--surface-container-highest #262626`, white text, radius 4px,
     Space Grotesk 700, font-size 18px, letter-spacing 0.16em, uppercase, padding ≈ `6px 11px`.
     Leading 15px trend glyph filled chartreuse (`#e3f70c`) for CALL / coral (`#ff7351`) for PUT.
   - Ticker + strike: Space Grotesk 700, 18px, tracking 0.14em, uppercase, color `#c9c8c6`.
   - Expiry + contracts: same but color `#9a9a98`.
   - Separators: 5px chartreuse dots at `rgba(227,247,12,0.55)`.
   - Chip font-size is **18px** in 9:16, **19px** in 4:3.

2. **Hero block** (flex:1, centered vertically, nudged up by `margin-top:-20`):
   - **Period** label at top of block: `MAY 2026`, Space Grotesk 700, 26px, tracking 0.28em,
     uppercase, color `#9a9a98`.
   - **PROFIT / LOSS row**, pushed down with `margin-top: 230px` (this gap is intentional;
     it seats the headline group lower, just above the stat panel):
     - Trend arrow (84px) in accent. **Both states use the SAME icon path, mirrored:** draw the
       Material `trending_down` path and apply `transform: scaleY(-1)` for the profit state so
       profit and loss arrows are identical shapes.
     - Label `PROFIT`/`LOSS`, Space Grotesk 700, 34px, tracking 0.2em, uppercase, in accent.
   - **Hero %**: Space Grotesk **900**, line-height 0.9, letter-spacing −0.05em, color = accent,
     `white-space: nowrap`, tabular figures, with accent text-glow
     `0 0 {80*glow}px rgba(accent, 0.45*glow)`. Font-size **auto-fits**: `min(240, 920 / (len*0.60))`
     where `len` = length of the formatted % string and 920 = content width, so long values
     (e.g. `+500.00%`) never overflow.
   - **Signed $ amount**: Space Grotesk 700, 72px, letter-spacing −0.03em, white, tabular,
     `nowrap`, **horizontally centered under the %** (wrap %+amount in an inline-flex column the
     width of the %, and center the amount row), `margin-top: 28px`. No label.

3. **Stat panel** (frosted card): bg `rgba(19,19,19,0.55)`, `backdrop-filter: blur(8px)`,
   radius 10px, inset hairline `inset 0 0 0 1px rgba(255,255,255,0.05)`. Three rows,
   each `padding: 34px 38px`, row divider `inset 0 1px 0 rgba(255,255,255,0.05)`:
   - `P&L %` → value in accent
   - `PREMIUM (COST)` → white
   - `CURRENT VALUE` → value in accent
   Row label: Space Grotesk 700, 24px, tracking 0.2em, uppercase, `#9a9a98`. Row value:
   Space Grotesk 700, 46px, letter-spacing −0.02em, tabular, `nowrap`.

4. **Footer**: left column: username (Space Grotesk 700, 30px, white) above date
   (Space Grotesk 700, 22px, tracking 0.2em, uppercase, `#767575`). `margin-top: 56px`.
   (Brand logo / wordmark / domain were intentionally removed.)

### 4:3 layout (1200×900)
Padding 64px. Contract chip centered at top (19px). Below it a horizontal row:
- **Left**: period → PROFIT/LOSS row → hero % (auto-fit `min(184, 510/(len*0.60))`) → centered
  signed $ amount (48px). 
- **Right** (flex:1): the same 3-row stat panel (labels `P&L %`, `PREMIUM`, `VALUE`;
  label 20px, value 38px, padding `26px 30px`).
Footer row: username (left) + date (right), 20–22px.

---

## Background & abstract geometry (kinetic)
Layered, behind all content, clipped to the card:
1. Base tonal gradient: `linear-gradient(180deg,#121210 0%,#0e0e0e 48%,#000000 100%)`.
2. **Sentiment glow**: `radial-gradient(90% 55% at 50% 32%, rgba(accent,0.16*glow) 0%, rgba(accent,0.05*glow) 35%, transparent 68%)`.
3. **Diagonal brand strokes** (echo the logo's parallel bars): two thick diagonal lines in accent
   at ~0.10 and ~0.06 opacity, 120px wide, running bottom-left → top-right.
4. **Hexagon mesh**: 3 concentric hexagon outlines (radii ~360/250/150) in accent at
   0.16/0.12/0.10 opacity, anchored bottom-right behind the stat panel.

### Optional custom background image
When `bgImage` is true: full-bleed `<img>` with `filter: grayscale(1) contrast(1.05) brightness(0.42)`,
then two scrims for legibility:
- `linear-gradient(180deg,rgba(8,8,8,0.55),rgba(8,8,8,0.30) 30%,rgba(8,8,8,0.78) 78%,rgba(0,0,0,0.94))`
- `radial-gradient(120% 70% at 50% 40%,transparent 30%,rgba(0,0,0,0.65))`
…then the sentiment glow on top. (The abstract geometry hides when a photo is used.)

---

## Design Tokens
Full set in `nexo-tokens.css`. Key values used by this card:

**Color**
- Accent / positive (chartreuse "Ignition"): `#e3f70c`
- Negative (coral): `#ff7351`
- Surfaces: base `#0e0e0e`, container-low `#131313`, container `#191a1a`, container-high `#1f2020`, container-highest `#262626`
- Text: primary `#ffffff`, variant `#adabaa`, plus card-specific `#c9c8c6` / `#9a9a98` / `#767575`

**Type**
- Display / numbers / labels: **Space Grotesk** (700 & 900; tabular-nums on all figures)
- Body/prose: **Manrope** (not used much on this card)
- Negative letter-spacing on big display (−0.02 to −0.05em); wide tracking on uppercase microtype (0.14–0.28em)

**Radius**: 2px (sm), 4px (cards/buttons/pills), 8–10px (panels). Sharp by default, no bubbly radii.

**Glow / shadow**: accent-tinted only, e.g. hero `0 0 80px rgba(227,247,12,0.45)`; pill dot `0 0 10px accent`.

**Spacing**: 4px grid (4/8/12/16/20/24/32/40/48/64). Card padding 64–80px.

---

## Assets
- **No logo art** is used in the final card (the Nexo wordmark + N glyph + domain were removed
  per the latest design). The card identifies itself purely through palette, type, and geometry.
- Material trending icons are inlined as SVG paths (no icon font needed); see `pnl-card.jsx`.
- `assets/custom-bg.jpg` is a sample photo only, to demonstrate the optional `bgImage` overlay.

## Files in this bundle
- `PnL Share Card.html`: runnable reference (open in a browser). Loads React 18 + Babel + the files below.
- `pnl-card.jsx`: **the design**. Contains `PnLCard`, `ContractChip`, `StatPanel`, `TrendArrow`,
  background + geometry, all formatting helpers. This is what to port.
- `nexo-tokens.css`: full Nexo color/type/spacing/radius/shadow token set.
- `design-canvas.jsx`, `tweaks-panel.jsx`: review scaffolding only (not part of the design).
- `assets/custom-bg.jpg`: sample bg for the optional image overlay.

To view the reference: serve the folder and open `PnL Share Card.html` (it needs the sibling
`.jsx`/`.css` files next to it).
