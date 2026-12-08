# mbt-motion

Rive- and Lottie-style animations, such as like buttons, toggles, loaders and onboarding illustrations, written as MoonBit code next to your app and played natively by Core Animation on macOS.

<img src="docs/film/weather.webp" width="320" alt="weather glyph: the sun morphs into a cloud, then rain">

```moonbit
let s = @Motion.scene(width=200, height=150)
let track = s.rect(size=(104, 60), radius=30, at=(100, 62), fill=Solid(grey))
let knob = s.rect(size=(52, 52), radius=26, at=(72, 62), fill=Solid(white))

let on = s.bool("on")
let flip = s.layer("flip")
let off_ = flip.state("off", set=[knob.position.set((72, 62))])
let on_ = flip.state("on", set=[knob.position.set((128, 62)), track.color.set(green)])
flip.transition(off_, on_, when=[on.is_true()], ease=@Motion.spring(bounce=0.3))
flip.transition(on_, off_, when=[on.is_false()], ease=@Motion.spring(bounce=0.3))
s.listen(track, Click, [on.toggle()])

let scene = s.build()
```

## How it works

```mermaid
flowchart LR
    A["your scene code<br/>@Motion · @MotionSvg"] --> C["@MotionCore<br/>pure evaluator"]
    E["click / input change"] --> C
    C -- "once per event" --> L["@MotionLower<br/>Core Animation keyframes"]
    L --> CA["Core Animation<br/>render server (Metal)"]
    C -. "verify: compare within 0.01 pt" .- CA
```

1. **Describe a scene in code:** shapes, bezier paths, text, gradients, masks, replicators, imported SVG and shader nodes. Animate them with tweens, springs, loops and staggers, and add a state machine with typed inputs and pointer listeners.
2. **Evaluate it with a pure core.** `@MotionCore` computes every property at any time for any sequence of events, including interrupted springs that keep their velocity. It runs on the native and js targets.
3. **Play it natively.** When a click or input change arrives, `@MotionLower` turns the result into Core Animation keyframes and hands them to the system. Apple's render server then plays them with Metal, off your main thread.
4. **Check it.** `verify` reads what Core Animation actually renders and compares it to the core.

Rive and Lottie compute every frame in your app's process. mbt-motion computes once per event, and the OS does the rest.

### Main-thread stalls

`moon run dev.mbtx bench` blocks the main thread for 500 ms during an animation. Distinct frames produced during the stall:

| | native (mbt-motion) | per-frame sampler (Rive/Lottie-style) |
|---|---|---|
| like-button | **30 / 30** | 1 / 30, frozen 492 ms |
| progress-ring | **30 / 30** | 1 / 30, frozen 498 ms |
| record-button | **30 / 30** | 1 / 30, frozen 493 ms |

The default run is headless: Core Animation's own renderer, on a background thread. `--visible` records a real window with ScreenCaptureKit to show what reaches the screen.

## Features

- **State machines:** bool, number, trigger and choice inputs; parallel layers; exit times; triggers and one-shots; number inputs that drive properties or scrub timelines; click, press and hover listeners hit-tested against the real shape.
- **Motion:** closed-form springs, cubic eases, `seq` / `par` / `stagger` / `loop`, path morphs between any two paths, trim, dashes, and animated gradient stops.
- **SVG import:** each SVG `id` becomes a typed handle you can animate, e.g. `art.node("leaf-1").scale.to(1, from=0)`.
- **Text:** measured with CoreText; animated labels like "42%" switch on native keyframes.
- **Shader nodes:** WGSL fragment shaders, translated to Metal at build time with naga. Their uniforms are ordinary animatable properties. Built-in effects: `noise_glow`, `frost`, `ripple`, `gradient_mesh`, `film_grain`.
- **Embedding:** Host bridges (`UiMotionAppKit`, `UiMotionUIKit`, `UiMotionDom`, `UiMotionSampler`) live in [opraying/ui-native](https://github.com/opraying/mbt-ui-native), keeping `opraying/motion` free of UI-layer dependencies.
- **Tooling:** a preview window with a scrubber, generated input controls and hot reload; deterministic WebP/MP4 recordings via [mbt-film](https://github.com/saiashirwad/mbt-film), posted on every PR.

## Gallery

Recorded from each example's scripted interaction (`moon run dev.mbtx film`).

| | | |
|---|---|---|
| <img src="docs/film/pin-drop.webp" width="260" alt="pin-drop"> | <img src="docs/film/weather.webp" width="260" alt="weather"> | <img src="docs/film/hold-to-delete.webp" width="260" alt="hold-to-delete"> |
| **pin-drop**<br>Imported SVG map; the pin flies on a spring and bends mid-flight when you change your mind | **weather**<br>One glyph: the sun morphs into a cloud, rays retract, rain falls from a replicator | **hold-to-delete**<br>Fill tracks the hold, drains from its own speed when let go; trash morphs into a check |
| <img src="docs/film/record-button.webp" width="260" alt="record-button"> | <img src="docs/film/like-button.webp" width="260" alt="like-button"> | <img src="docs/film/toggle.webp" width="260" alt="toggle"> |
| **record-button**<br>Disc to stop square; a replicated waveform and a timer that keep playing through stalls | **like-button**<br>Press squash, outline-to-fill morph, replicated burst, rolling count | **toggle**<br>Spring flip, pressed stretch, interruptible mid-flight |

More scenes (loader, tab bar, progress ring, shader and SVG demos, test scenes) live in `examples/` and `docs/film/`.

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
| `motion/` | Authoring API (`@Motion`) and built-in shader effects |
| `svg/` | SVG import |
| `lower/` | Scene and events → Core Animation keyframes |
| `examples/` | All 15 examples, with scripted interactions and tests |
| `widget/` | `MotionView` controller, fit and Reduce Motion policy |
| `MotionCa/`, `apple/` | Core Animation & Metal backend (`CABackend`, `Stage`), preview, verifier, benchmarks |
| `MotionWaapi/` | Web Animations API backend (`WaapiBackend`) over `opraying/js/Animation` |

[DESIGN.md](DESIGN.md) documents the model, the lowering contract and every design decision.

## Status

macOS only for now. iOS can reuse the same `CALayer` and Metal code with a UIKit host. Other platforms would need a new renderer; scenes, the core and `.wgsl` shaders are already portable.

Known limits:
- Shader nodes are drawn by the app each frame, so their pixels pause during a main-thread stall; their layer motion keeps playing.
- A few rare cases still use the per-frame sampler (nested replicators, dash-count changes, gradient kind switches); no example hits them.

Built on [opraying](https://github.com/opraying)'s MoonBit platform bindings (`objc2`, `js`).
