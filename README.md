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
| `examples/` | `toggle`, `checkmark`, `gallery`, `onboarding` (SVG illustration, staggered springs, parallax), each with a scripted event trace and tests. |
| `lower/` | Pure: autoplay timeline to exact Core Animation keyframe tracks; replay test against `core`. |
| `macos/ca/` | Layer tree, native animations, sampler, CoreText text measuring, presentation-layer measuring. |
| `macos/demo/` | Side-by-side window, headless snapshots, `--verify`. |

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
moon run dev.mbtx fetch-vendor                # clones opraying/mbt-objc2 at the pinned SHA
moon run dev.mbtx check                       # fmt, check, tests (native + js), .mbti drift
moon run dev.mbtx verify [example...]         # native and sampled layers vs core, headless
moon run dev.mbtx run checkmark --snapshot out.png --at 0.5   # headless PNG at t=0.5
moon run dev.mbtx run toggle [--script] [--at T] [--seconds N] # window (pointer drives it)
```

`--snapshot` never shows a window or activates the app: the sampler sets
the layer tree to the frame at `--at` (script events included) and it is
drawn with `renderInContext`. `verify` uses an offscreen, transparent,
ordered-back window only because presentation layers need one.

## What is native today

Autoplay timeline properties lower to Core Animation (position, anchor,
rotation, scale, opacity, visibility, size and rect/ellipse outline with
corner radius, solid fill, stroke colour and width, trim, dash phase, shadow,
text content). Everything else is drawn by the sampler each tick: the state
machine, drives, one-shots, springs, gradients, dashes, path morphs,
replicated copies, and properties animated in more than one loop. `lower.plan`
lists each sampled property and why.
