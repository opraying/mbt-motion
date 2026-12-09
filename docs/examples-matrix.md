# Examples × capability matrix

Inventory of what Face A demos cover today (`examples/MotionExamples`, plus Preview-only `inputs`).  
`gallery` is a **single tech-demo scene** of native channels, not a multi-example hub.  
Preview is pivoting to **CA | WKWebView** side-by-side (shared controller); this file is inventory only.

Legend: **●** strong / primary demo · **○** present but thin · **—** absent

| Capability                    | pin-drop | hold-to-delete | record-button | weather | toggle | checkmark | gallery | lab | voice-orb | glass-card | onboarding | like-button | loader-to-result | tab-bar | progress-ring | shimmer | inputs |
| ----------------------------- | -------- | -------------- | ------------- | ------- | ------ | --------- | ------- | --- | --------- | ---------- | ---------- | ----------- | ---------------- | ------- | ------------- | ------- | ------ |
| Spring / interrupt            | ●        | ●              | ●             | ○       | ●      | ○         | ○       | ●   | —         | ○          | ●          | ●           | ●                | ●       | ●             | —       | ●      |
| Path morph                    | ○        | ●              | ●             | ●       | —      | —         | ●       | ●   | —         | —          | —          | ●           | ●                | —       | ●             | —       | —      |
| Trim / stroke draw-on         | —        | —              | —             | —       | —      | ●         | ●       | ○   | —         | —          | —          | —           | ●                | —       | ●             | —       | —      |
| Replicator (delay copies)     | ●        | —              | ●             | ●       | —      | ●         | ●       | ●   | —         | —          | —          | ●           | —                | —       | ●             | —       | —      |
| SVG import                    | ●        | —              | —             | —       | —      | —         | —       | —   | —         | —          | ●          | —           | —                | —       | —             | —       | —      |
| Text / glyphs (native string) | —        | ●              | ●             | —       | ●      | —         | ●       | ●   | —         | ●          | —          | ●           | ●                | ●       | ●             | ●       | —      |
| Gradients                     | —        | —              | —             | —       | —      | —         | —       | ●   | —         | ●          | —          | —           | —                | —       | ●             | ●       | —      |
| Dashes / dash phase           | —        | —              | —             | —       | —      | —         | —       | ●   | —         | —          | —          | —           | —                | —       | —             | —       | —      |
| Shadows                       | ●        | ●              | —             | —       | —      | —         | ●       | ○   | —         | —          | —          | —           | —                | —       | —             | ●       | ●      |
| State machine                 | ●        | ●              | ●             | ●       | ●      | ●         | —       | ●   | ○         | ●          | ●          | ●           | ●                | ●       | ●             | —       | ●      |
| Pointer (press/hover)         | ●        | ●              | ●             | —       | ●      | ●         | —       | ●   | —         | ●          | —          | ●           | —                | ●       | —             | —       | —      |
| Plan forever loops            | —        | —              | ●             | ●       | —      | —         | ●       | ●   | —         | —          | —          | —           | —                | —       | —             | ●       | —      |
| Shimmer (native band)         | —        | —              | —             | —       | —      | —         | —       | —   | —         | —          | —          | —           | —                | —       | —             | ●       | —      |
| Number drive / scrub          | —        | —              | —             | —       | —      | —         | —       | ●   | ●         | —          | ●          | —           | —                | —       | ●             | —       | ●      |
| Shader nodes                  | —        | —              | —             | —       | —      | —         | —       | —   | ●         | ●          | —          | —           | —                | —       | —             | —       | —      |
| Mask                          | —        | —              | —             | —       | —      | —         | —       | —   | —         | —          | —          | —           | —                | —       | ●             | ●       | —      |
| Face B (host Change)          | —        | —              | —             | —       | —      | —         | —       | —   | —         | —          | —          | —           | —                | —       | —             | —       | —      |

## Gaps (capability with no/weak example)

| Gap                                 | Notes                                                                 |
| ----------------------------------- | --------------------------------------------------------------------- |
| Face B / ui-native host transitions | No MotionExamples coverage; lives in ui-native `motion_demo`          |
| Productized content blur / CIFilter | Spike only (`MotionSpike blur`); not in examples                      |
| Backdrop / true glass               | Out of scope / unproven; glass-card is frost **shader**, not backdrop |
| Dashes                              | Only **lab**                                                          |
| SVG import                          | Only **pin-drop** + **onboarding**                                    |
| Shimmer                             | Only **shimmer**; no film poster in `docs/film` yet                   |
| Target report (Plan/Live/Sampled)   | DESIGN roadmap §9 — tooling, not an example                           |
| WAAPI / Web parity demos            | MotionWaapi exists; Preview CA\|Web redesign is next                  |

## Known example bugs (noted, not fixed in this pass)

- **shimmer** title `"Updating…"`: `at=(24,22)` is the **box center** in parent-local space; with `align=Left` and `box=(200,20)` most of the string sits left of the card → cropped to `"g…"`. Fix: center near `(124, 28)` so the left edge aligns with bar padding (~24), matching `shimmer_bar` placement.

## Roadmap leftovers that unlock stronger motion (non-shader first)

From `/Users/kee/Workspace/mbt-platforms/mbt-motion/DESIGN.md` roadmap §6–9 and phase-2 notes:

1. **Lowering visibility report** — Plan / Live / Sampled per property (motionir-style target report).
2. **Productize content blur** (`CALayer.filters` + `CIGaussianBlur`) once capture path is solved (`CARenderer` misses filters).
3. **Face B `since:`** — list-cell recycle / shimmer phase-lock on UI keyframes.
4. **Enter/exit + shared-element vocabulary** for host nodes (fade/grow/pop/slide; matched geometry).
5. **MotionQuery overlays** in film/Preview (bounds / intervals) — already landed as `@MotionQuery` package.
6. Shader off-main-thread — deferred; C spike PASS but not wired into `Stage`.
