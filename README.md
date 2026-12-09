# opraying/motion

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

|               | native (mbt-motion) | per-frame sampler (Rive/Lottie-style) |
| ------------- | ------------------- | ------------------------------------- |
| like-button   | **30 / 30**         | 1 / 30, frozen 492 ms                 |
| progress-ring | **30 / 30**         | 1 / 30, frozen 498 ms                 |
| record-button | **30 / 30**         | 1 / 30, frozen 493 ms                 |

The default run is headless: Core Animation's own renderer, on a background thread. `--visible` records a real window with ScreenCaptureKit to show what reaches the screen.

## Features

- **State machines:** bool, number, trigger and choice inputs; parallel layers; exit times; triggers and one-shots; number inputs that drive properties or scrub timelines; click, press and hover listeners hit-tested against the real shape.
- **Motion:** closed-form springs, cubic eases, `seq` / `par` / `stagger` / `loop`, path morphs between any two paths, trim, dashes, and animated gradient stops.
- **SVG import:** each SVG `id` becomes a typed handle you can animate, e.g. `art.node("leaf-1").scale.to(1, from=0)`.
- **Text:** measured with CoreText; animated labels like "42%" switch on native keyframes.
- **Native shimmer:** clipped gradient light bands on forever `position` loops (skeleton / thinking chrome); Core Animation Plan channels, so they keep sweeping through main-thread stalls — see the `shimmer` example.
- **Shader nodes:** WGSL fragment shaders, translated to Metal at build time with naga. Their uniforms are ordinary animatable properties. Built-in effects: `noise_glow`, `frost`, `ripple`, `gradient_mesh`, `film_grain`.
- **Embedding:** Host bridges (`UiMotionAppKit`, `UiMotionUIKit`, `UiMotionDom`, `UiMotionSampler`) live in [opraying/ui-native](https://github.com/opraying/mbt-ui-native), keeping `opraying/motion` free of UI-layer dependencies.
- **Tooling:** a preview window with a scrubber, generated input controls and hot reload; deterministic WebP/MP4 recordings via [mbt-film](https://github.com/saiashirwad/mbt-film), posted on every PR.

## Gallery

Recorded from each example's scripted interaction (`moon run dev.mbtx film`).

|                                                                                                              |                                                                                                   |                                                                                                              |
| ------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| <img src="docs/film/pin-drop.webp" width="260" alt="pin-drop">                                               | <img src="docs/film/weather.webp" width="260" alt="weather">                                      | <img src="docs/film/hold-to-delete.webp" width="260" alt="hold-to-delete">                                   |
| **pin-drop**<br>Imported SVG map; the pin flies on a spring and bends mid-flight when you change your mind   | **weather**<br>One glyph: the sun morphs into a cloud, rays retract, rain falls from a replicator | **hold-to-delete**<br>Fill tracks the hold, drains from its own speed when let go; trash morphs into a check |
| <img src="docs/film/record-button.webp" width="260" alt="record-button">                                     | <img src="docs/film/like-button.webp" width="260" alt="like-button">                              | <img src="docs/film/toggle.webp" width="260" alt="toggle">                                                   |
| **record-button**<br>Disc to stop square; a replicated waveform and a timer that keep playing through stalls | **like-button**<br>Press squash, outline-to-fill morph, replicated burst, rolling count           | **toggle**<br>Spring flip, pressed stretch, interruptible mid-flight                                         |

More scenes (loader, tab bar, progress ring, shader and SVG demos, test scenes) live in `examples/` and `docs/film/`.

## Getting started

Requires macOS, [MoonBit](https://www.moonbitlang.com), and Xcode command line tools.

```sh
moon run dev.mbtx fetch-vendor            # vendored deps at pinned SHAs
moon run dev.mbtx check                   # fmt, type check, tests (native + js), generated-file drift
moon run dev.mbtx preview like-button     # authoring window: CA | Web panes, scrubber, inputs, hot reload
moon run dev.mbtx run like-button         # demo window, native vs sampler side by side
moon run dev.mbtx verify                  # native output vs core, every example (headless)
moon run dev.mbtx bench [--visible]       # main-thread stall benchmark
moon run dev.mbtx film [example...]       # docs/film/<name>.webp + .mp4
moon run dev.mbtx shaders                 # shaders/*.wgsl → Metal (installs naga-cli if needed)
```

Headless commands (`verify`, `bench`, `film`, `--snapshot`) never show a window or take focus.

## Two faces

mbt-motion has two faces that share one core (curve maths, the Hermite fitter, the additive residual model) and one set of backends:

- **Face A, the scene player (above).** mbt-motion owns a layer tree of its own (`Stage`). Timelines and a state machine decide what moves; the result is lowered to Core Animation keyframes.
- **Face B, UI motion.** The host UI owns its nodes (ui-native `NSView`s, plain `CALayer`s, DOM elements) and decides the final value. mbt-motion only decides _how_ to get from the old value to the new one: the curve, the interruption and the lowering. `@MotionUi` describes one such transition as a `Change` in one of two modes: `FromPresentation` (the animation starts from what is on screen) or `Residual` (an additive `(from - to) -> 0` on top of the final model value). `lower_change` turns it into a `Basic`, `Spring` or `Keyframes` animation for a `Backend`:
  - `CABackend` (`MotionCa`): Core Animation on macOS; the same `CALayer` code serves UIKit.
  - `WaapiBackend` (`MotionWaapi`): Web Animations API.
  - `SamplerBackend` (`MotionUi`): per-frame sampling for platforms without a compositor animation API and for tests.

  Hosts plug in through ui-native's optional `MotionOps` capability (`UiMotionAppKit.AppKitMotion`, `UiMotionUIKit.UIKitMotion`, `UiMotionDom.DomMotion`), so ui-native does not have to depend on mbt-motion to stay usable.

## Layout

| Path                          | What                                                                                                                                                                                                      |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `MotionCore/`                 | Pure model and evaluator: values, paths, springs, timelines, state machine, `Player`, hit testing (`native+js`)                                                                                           |
| `MotionCurve/`                | Unified `Curve` (`Instant`, `Timing`, `Spring` with `play_in`, delay) and the presets `standard`, `in_out`, `relaxed`, `smooth`, `snappy`, `bouncy`, `gentle`, `interactive`, `soft`, `pop` (`native+js`) |
| `Motion/`                     | Authoring API (`@Motion`) and built-in shader effects (`native+js`)                                                                                                                                       |
| `MotionSvg/`                  | SVG import (`native+js`)                                                                                                                                                                                  |
| `MotionLower/`                | Scene and events → Core Animation keyframe plans and live ops; Hermite fitting (`native+js`)                                                                                                              |
| `MotionUi/`                   | Face B: `Change`, `Mode::{FromPresentation, Residual}`, `lower_change`, `Backend` trait, `SamplerBackend` (`native+js`)                                                                                   |
| `MotionWidget/`               | Playback `Controller` for embedded scenes (play, pause, seek, bindings, fit, Reduce Motion policy) (`native+js`)                                                                                          |
| `examples/`, `cmd/`, `bench/` | `MotionExamples`, `MotionCli`, `MotionBench` (`native+js`)                                                                                                                                                |
| `MotionCa/`                   | Core Animation & Metal backend: `Stage` (face A) and `CABackend` (face B)                                                                                                                                 |
| `MotionWaapi/`                | Web Animations API backend (`WaapiBackend`) over `opraying/js/Animation` (`js`)                                                                                                                           |
| `apple/`                      | Apple dev tools: `cmd/MotionVerify` (demo + verifier), `cmd/MotionPreview`, `bench/MotionCaBench`, `spike/MotionSpike` (Core Animation spikes)                                                            |
| `tools/film/`                 | `MotionFilm`: deterministic WebP/MP4 recordings through mbt-film                                                                                                                                          |

Host bridges (`UiMotionAppKit`, `UiMotionUIKit`, `UiMotionDom`, `UiMotionSampler`) and the embedded-scene view (`MotionView` / `MotionHost`) live in [opraying/ui-native](https://github.com/opraying/mbt-ui-native).

The model, the lowering contract and every design decision are in `/Users/kee/Workspace/mbt-platforms/mbt-motion/DESIGN.md`.

## Status

macOS only for now. iOS can reuse the same `CALayer` and Metal code with a UIKit host. Other platforms would need a new renderer; scenes, the core and `.wgsl` shaders are already portable.

Known limits:

- Shader nodes are drawn by the app each frame, so their pixels pause during a main-thread stall; their layer motion keeps playing.
- A few rare cases still use the per-frame sampler (nested replicators, dash-count changes, gradient kind switches); no example hits them.
- Live Apple tools (`MotionPreview`, `MotionVerify` window, `MotionCaBench --visible`) and ui-native `MotionHost` pace with `NSView::on_display_frame` (`CAFrameRateRange(60, 120, 120)`). Headless `MotionCaBench` (CARenderer, no presenting view) still uses an `NSTimer` at 60 Hz to match capture.
- Loop hygiene (uncommitted): Host InactivePause (non-key freezes forever loops with phase), `bind_restart` sequence replay; Host Face-A `since` via `Stage::play(from: t)`; declarative UI `since:` deferred. Foundation items 1–5 are enough to start rendering-effects research.
- Submission hygiene (uncommitted): live ticks of `MotionHost`, Preview, Verify and Bench use one outer `CATransaction`. Replaced offscreen shader images and removed stages are held until the next frame starts, so their last reference is not dropped inside commit.
- Embedded `MotionHost` forwards view pointer events into the scene via `Controller::pointer` (uncommitted): flipped-view → `placement`/`to_scene`, Press/Move/Release (Hover exit / cancel → off-stage), aligned with Preview/Verify.
- The embedded-scene view in ui-native (`MotionHost`) attaches native animations and uses an event-driven hybrid clock (uncommitted): while the controller runs, Core Animation owns the stage clock between ticks (`Stage::play` + container `speed = rate`, re-anchored only on remount / run-state / rate / external seek); when paused, hidden or rate 0 it `seek`s. Display-link `dt` is capped at 1 s so the controller can catch a typical stall without snapping the picture back. Live ops still apply only on ticks (see "MotionView" in `/Users/kee/Workspace/mbt-platforms/mbt-motion/DESIGN.md`).
- iOS: `CABackend` has a `centered_anchor` option for UIKit's `anchorPoint = (0.5, 0.5)`, and ui-native has `UiMotionUIKit`, but there is no iOS host or iOS test in this repository.

Built on [opraying](https://github.com/opraying)'s MoonBit platform bindings (`objc2`, `js`).

Commands and invariants are in [`AGENTS.md`](AGENTS.md). Release notes are in [`CHANGELOG.md`](CHANGELOG.md). Apache-2.0 (see [LICENSE](LICENSE)).
