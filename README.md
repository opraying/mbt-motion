# mbt-motion

Code-first motion graphics in MoonBit for Apple platforms: micro-interactions,
state-driven icons, loaders. Scenes are written next to app code, evaluated
exactly by a pure core, and played by Core Animation. See [DESIGN.md](DESIGN.md)
for the model, the API and the lowering contract.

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

## Layout

| Path | What |
| --- | --- |
| `core/` | Pure (native + js): values, paths, eases and springs, timelines, state machine, `Player`, frames, hit testing. |
| `motion/` | Authoring API (`@motion`): builder and typed handles. |
| `svg/` | Pure: SVG import into a `Builder` with id handles (`svg.node("leaf-1").rotation.to(...)`), arcs, gradients, warnings. |
| `examples/` | `toggle`, `checkmark`, `gallery`, `voice-orb`, `glass-card`, `lab`, `onboarding` (SVG illustration, staggered springs, parallax) and the designer gallery (`like-button`, `loader-to-result`, `tab-bar`, `progress-ring`, `download-button`, `notification-stack`, `confetti`, `skeleton-shimmer`), each with a scripted event trace and tests. |
| `lower/` | Pure: autoplay timeline to exact Core Animation keyframe tracks; replay test against `core`. |
| `macos/ca/` | Layer tree, native animations, sampler, CoreText text measuring, presentation-layer measuring. |
| `macos/demo/` | Side-by-side window, headless snapshots, `--verify`. |
| `macos/film/` | Deterministic WebP + MP4 recordings of every example, via [mbt-film](https://github.com/saiashirwad/mbt-film). |
| `macos/preview/` | Authoring preview: scrubber, speed, generated input controls, state readout, hot reload. |
| `widget/` | Pure `Controller` (playback, inputs, callbacks), fit math, loop and Reduce Motion policy. |
| `macos/motionview/` | `MotionView` for [opraying/ui-native](https://github.com/opraying/mbt-ui-native): `motion_view` + `MotionHost`. |
| `macos/uidemo/` | ui-native settings screen with a MotionView switch and success badge. |

## SVG and text

```moonbit
let s = @motion.scene(width=320, height=520)
let art = @svg.import_svg(s, svg_source, name="art", clip=true)
s.play(art.node("leaf-1").scale.to(1, from=0, ease=@motion.spring(bounce=0.4)))
let (x, y) = art.home("hills")
s.drive(scroll, art.node("hills").position, (x, y), (x, y - 40))
```

Unsupported SVG features land in `art.warnings`. Text without a box is
measured through `@motion.Measure` (an estimate in pure code, CoreText on
macOS); see DESIGN.md.

## Run

```sh
moon run dev.mbtx fetch-vendor                # clones opraying/mbt-objc2 and ui-native (+deps) at pinned SHAs
moon run dev.mbtx shaders                     # shaders/*.wgsl -> MSL with naga (installs naga-cli into _tools)
moon run dev.mbtx check                       # shader drift, fmt, check, tests (native + js), .mbti drift
moon run dev.mbtx verify [example...]         # native and sampled layers vs core, headless
moon run dev.mbtx bench [example]             # 500 ms main-thread stall: native vs sampler frames, headless (CARenderer)
moon run dev.mbtx bench [example] --visible   # same, on screen, recorded with ScreenCaptureKit (Screen Recording permission)
moon run dev.mbtx run checkmark --snapshot out.png --at 0.5   # headless PNG at t=0.5 (add --native for the native stage)
moon run dev.mbtx film [example...]                # docs/film/<name>.webp + .mp4, 60 fps, 2x
moon run dev.mbtx ui-snapshot --snapshot out.png --toggle --save --at 1   # headless ui-native demo
moon run dev.mbtx run toggle [--script] [--at T] [--seconds N] # window (pointer drives it)
moon run dev.mbtx preview [example]           # authoring window; rebuilds and relaunches on .mbt changes
# headless preview window (controls included), built by `preview`:
_build/native/release/build/saiashirwad/motion/macos/preview/preview.exe inputs --snapshot out.png --at 0.6 --set size=1.3 mood=warm
```

`--snapshot` never shows a window or activates the app: the sampler sets
the layer tree to the frame at `--at` (script events included) and it is
drawn with `renderInContext`. `verify` uses an offscreen, transparent,
ordered-back window only because presentation layers need one.

## What is native today

Nearly everything plays in Core Animation without per-frame work
(`@lower.Native`): autoplay timelines (springs, gradients with moving
stops, dashes, path morphs, properties in several loops), replicators
(`CAReplicatorLayer`), and at every event the state machine (targets as
model values, blends as additive offsets decaying to zero, so interruptions
stay continuous), state timelines, trigger one-shots and number drives
(scrubs as paused animations). The sampler only draws what `plan.sampled`
lists, with reasons (today: smoothed label text, dash count changes,
linear/radial gradient switches). `verify` replays every example's
script and reports the worst native error per kind.

```moonbit
let native = @lower.Native::new(scene)
let stage = @ca.Stage::new(scene, native~)
let player = @core.Player::new(scene)
stage.start(player)
// on each event (and each player.next_pass(t) time):
player.send(event)
stage.apply(native.react(player, event.at))
```

## Shader nodes

A shader node is a box drawn by a GPU fragment shader written in WGSL,
translated to Metal at build time with naga and drawn into a
`CAMetalLayer`. Its uniforms are ordinary animatable
properties, so they tween, take state targets and follow number inputs:

```moonbit
let glow = @motion.noise_glow(color=@motion.hex(0x7D7AFF))
let orb = s.shader(size=(200, 200), at=(120, 120), program=glow.program, uniforms=glow.uniforms)
let level = s.number("level", smooth=@motion.spring(duration=0.35, bounce=0.25))
s.drive(level, orb.num("intensity"), 0.2, 1.0)
s.drive(level, orb.node.scale, 0.86, 1.08)
```

Built-in effects: `noise_glow`, `frost`, `ripple`, `gradient_mesh`,
`film_grain`. Your own shader: put `<name>.wgsl` (a `struct Uniforms`
starting `time: f32, size: vec2f` and `fn shade(uv: vec2f, u: Uniforms) ->
vec4f`) in a `shaders/` directory of your package, run `moon run dev.mbtx
shaders`, commit `shaders_generated.mbt`, and pass `program=<name>_shader`
with `@motion.float`/`float2`/`rgba` uniforms. Snapshots render shaders offscreen; `verify` checks the uniform
values sent to the GPU against the core (pixels are not verified). See
DESIGN.md, "Shader nodes".

## Gallery

Every example, recorded offscreen at 2x and 60 fps from its scripted event
trace (`moon run dev.mbtx film`, which writes `docs/film/<name>.webp` and
`.mp4`). The cursor and click rings show pointer events; a caption shows
other input changes. Shader nodes render through the offscreen Metal path.
Pull requests get every recording as a sticky comment
(`.github/workflows/film.yml`).

### toggle

Switch: spring flip, pressed stretch, interrupted mid-flight.

![toggle](docs/film/toggle.webp)

### checkmark

Badge: disc pop, ripple, replicated burst and trim draw-on; click to squash.

![checkmark](docs/film/checkmark.webp)

### gallery

Test sheet of every natively lowered channel: outline clamp, morph, trim, shadow, nested loops.

![gallery](docs/film/gallery.webp)

### lab

Native-lowering lab: state machine, springs, gradients, dashes, morphs, replicators and drives, all played by Core Animation.

![lab](docs/film/lab.webp)

### voice-orb

Recording orb: GPU noise-glow shader driven by a smoothed level, pulsing rings.

![voice-orb](docs/film/voice-orb.webp)

### glass-card

Frosted-glass shader card on a mesh gradient; press ripples, hover lights the rim.

![glass-card](docs/film/glass-card.webp)

### onboarding

Imported SVG illustration springs in; a scroll input parallaxes its layers (CoreText-measured text).

![onboarding](docs/film/onboarding.webp)

### like-button

Heart: press squash, outline-to-fill morph, ring and replicated burst, rolling count.

![like-button](docs/film/like-button.webp)

### loader-to-result

Spinner arc chases its tail, then morphs into a check or a shaking cross.

![loader-to-result](docs/film/loader-to-result.webp)

### tab-bar

Pill indicator on two springs stretches to the target tab; icons scale, tint and rise.

![tab-bar](docs/film/tab-bar.webp)

### progress-ring

Spring-smoothed gradient ring and percentage; completion pulse and check.

![progress-ring](docs/film/progress-ring.webp)

### download-button

Pill to circular progress to check and back; the stop square cancels.

![download-button](docs/film/download-button.webp)

### notification-stack

Cards drop in on staggered springs, stack with depth, swipe away on dismiss.

![notification-stack](docs/film/notification-stack.webp)

### confetti

One-shot burst: five replicators of shapes and tints, then streamers rain down.

![confetti](docs/film/confetti.webp)

### skeleton-shimmer

Placeholder rows with a staggered gradient glint, crossfading to real content.

![skeleton-shimmer](docs/film/skeleton-shimmer.webp)
