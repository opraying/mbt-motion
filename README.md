# mbt-motion

Rive- and Lottie-style animations, such as like buttons, toggles, loaders and onboarding illustrations, written as MoonBit code next to your app and played natively by Core Animation on macOS.

<img src="docs/film/like-button.webp" width="320" alt="like button">

```moonbit
let s = @motion.scene(width=200, height=150)
let track = s.rect(size=(104, 60), radius=30, at=(100, 62), fill=Solid(grey))
let knob = s.rect(size=(52, 52), radius=26, at=(72, 62), fill=Solid(white))

let on = s.bool("on")
let flip = s.layer("flip")
let off_ = flip.state("off", set=[knob.position.set((72, 62))])
let on_ = flip.state("on", set=[knob.position.set((128, 62)), track.color.set(green)])
flip.transition(off_, on_, when=[on.is_true()], ease=@motion.spring(bounce=0.3))
flip.transition(on_, off_, when=[on.is_false()], ease=@motion.spring(bounce=0.3))
s.listen(track, Click, [on.toggle()])

let scene = s.build()
```

## How it works

```mermaid
flowchart LR
    A["your scene code<br/>@motion · @svg"] --> C["@core<br/>pure evaluator"]
    E["click / input change"] --> C
    C -- "once per event" --> L["@lower<br/>Core Animation keyframes"]
    L --> CA["Core Animation<br/>render server (Metal)"]
    C -. "verify: compare within 0.01 pt" .- CA
```

1. **Describe a scene in code:** shapes, bezier paths, text, gradients, masks, replicators, imported SVG and shader nodes. Animate them with tweens, springs, loops and staggers, and add a state machine with typed inputs and pointer listeners.
2. **Evaluate it with a pure core.** `@core` computes every property at any time for any sequence of events, including interrupted springs that keep their velocity. It runs on the native and js targets.
3. **Play it natively.** When a click or input change arrives, `@lower` turns the result into Core Animation keyframes and hands them to the system. Apple's render server then plays them with Metal, off your main thread.
4. **Check it.** `verify` reads what Core Animation actually renders and compares it to the core.

Rive and Lottie compute every frame in your app's process. mbt-motion computes once per event, and the OS does the rest.

### Main-thread stalls

`moon run dev.mbtx bench` blocks the main thread for 500 ms during an animation. Distinct frames produced during the stall:

| | native (mbt-motion) | per-frame sampler (Rive/Lottie-style) |
|---|---|---|
| like-button | **30 / 30** | 1 / 30, frozen 492 ms |
| progress-ring | **30 / 30** | 1 / 30, frozen 498 ms |

The default run is headless: Core Animation's own renderer, on a background thread. `--visible` records a real window with ScreenCaptureKit to show what reaches the screen.

## Features

- **State machines:** bool, number, trigger and choice inputs; parallel layers; exit times; triggers and one-shots; number inputs that drive properties or scrub timelines; click, press and hover listeners hit-tested against the real shape.
- **Motion:** closed-form springs, cubic eases, `seq` / `par` / `stagger` / `loop`, path morphs between any two paths, trim, dashes, and animated gradient stops.
- **SVG import:** each SVG `id` becomes a typed handle you can animate, e.g. `art.node("leaf-1").scale.to(1, from=0)`.
- **Text:** measured with CoreText; animated labels like "42%" switch on native keyframes.
- **Shader nodes:** WGSL fragment shaders, translated to Metal at build time with naga. Their uniforms are ordinary animatable properties. Built-in effects: `noise_glow`, `frost`, `ripple`, `gradient_mesh`, `film_grain`.
- **Embedding:** `MotionView` for [opraying/ui-native](https://github.com/opraying/mbt-ui-native) apps, with play, seek, inputs, callbacks, fit modes and Reduce Motion support.
- **Tooling:** a preview window with a scrubber, generated input controls and hot reload; deterministic WebP/MP4 recordings via [mbt-film](https://github.com/saiashirwad/mbt-film), posted on every PR.

## Gallery

Every example, recorded from its scripted interaction (`moon run dev.mbtx film`).

| | | |
|---|---|---|
| <img src="docs/film/like-button.webp" width="260" alt="like-button"> | <img src="docs/film/toggle.webp" width="260" alt="toggle"> | <img src="docs/film/loader-to-result.webp" width="260" alt="loader-to-result"> |
| **like-button**<br>Press squash, outline-to-fill morph, replicated burst, rolling count | **toggle**<br>Spring flip, pressed stretch, interruptible mid-flight | **loader-to-result**<br>Spinner arc that morphs into a check or a shaking cross |
| <img src="docs/film/tab-bar.webp" width="260" alt="tab-bar"> | <img src="docs/film/progress-ring.webp" width="260" alt="progress-ring"> | <img src="docs/film/download-button.webp" width="260" alt="download-button"> |
| **tab-bar**<br>Indicator on two springs stretches toward the target tab | **progress-ring**<br>Spring-smoothed gradient ring, completion pulse and check | **download-button**<br>Pill → progress circle → check → pill; stop cancels |
| <img src="docs/film/notification-stack.webp" width="260" alt="notification-stack"> | <img src="docs/film/checkmark.webp" width="260" alt="checkmark"> | <img src="docs/film/confetti.webp" width="260" alt="confetti"> |
| **notification-stack**<br>Cards drop in on staggered springs and swipe away | **checkmark**<br>Disc pop, ripple, replicated burst, trim draw-on | **confetti**<br>Five replicators of shapes and tints, then streamers |
| <img src="docs/film/skeleton-shimmer.webp" width="260" alt="skeleton-shimmer"> | <img src="docs/film/onboarding.webp" width="260" alt="onboarding"> | <img src="docs/film/voice-orb.webp" width="260" alt="voice-orb"> |
| **skeleton-shimmer**<br>Gradient glint loop crossfading to real content | **onboarding**<br>Imported SVG springs in; a scroll input drives parallax | **voice-orb**<br>Metal noise-glow shader driven by a smoothed level |
| <img src="docs/film/glass-card.webp" width="260" alt="glass-card"> | <img src="docs/film/lab.webp" width="260" alt="lab"> | <img src="docs/film/gallery.webp" width="260" alt="gallery"> |
| **glass-card**<br>Frosted-glass shader card with a ripple on press | **lab**<br>Test scene for every native-lowering feature | **gallery**<br>Test sheet: outline clamp, morph, trim, shadow, nested loops |

## Getting started

Requires macOS, [MoonBit](https://www.moonbitlang.com), and Xcode command line tools.

```sh
moon run dev.mbtx fetch-vendor            # vendored deps at pinned SHAs
moon run dev.mbtx check                   # fmt, type check, tests (native + js), generated-file drift
moon run dev.mbtx preview like-button     # authoring window: scrubber, inputs, hot reload
moon run dev.mbtx run like-button         # demo window, native vs sampler side by side
moon run dev.mbtx verify                  # native output vs core, every example (headless)
moon run dev.mbtx bench [--visible]       # main-thread stall benchmark
moon run dev.mbtx film [example...]       # docs/film/<name>.webp + .mp4
moon run dev.mbtx shaders                 # shaders/*.wgsl → Metal (installs naga-cli if needed)
```

Headless commands (`verify`, `bench`, `film`, `--snapshot`) never show a window or take focus.

## Layout

| Path | What |
|---|---|
| `core/` | Pure model and evaluator: values, paths, springs, timelines, state machine, `Player`, hit testing |
| `motion/` | Authoring API (`@motion`) and built-in shader effects |
| `svg/` | SVG import |
| `lower/` | Scene and events → Core Animation keyframes |
| `examples/` | All 15 examples, with scripted interactions and tests |
| `widget/` | `MotionView` controller, fit and Reduce Motion policy |
| `macos/ca/` | Core Animation stage, Metal shader nodes, CoreText |
| `macos/{demo,preview,film,bench}/` | Tools |
| `macos/{motionview,uidemo}/` | ui-native integration and demo |

[DESIGN.md](DESIGN.md) documents the model, the lowering contract and every design decision.

## Status

macOS only for now. iOS can reuse the same `CALayer` and Metal code with a UIKit host. Other platforms would need a new renderer; scenes, the core and `.wgsl` shaders are already portable.

Known limits:
- Shader nodes are drawn by the app each frame, so their pixels pause during a main-thread stall; their layer motion keeps playing.
- A few rare cases still use the per-frame sampler (nested replicators, dash-count changes, gradient kind switches); no example hits them.

Built on [opraying](https://github.com/opraying)'s MoonBit packages (`objc2`, `ui-native`).
