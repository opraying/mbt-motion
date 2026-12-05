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
| `examples/` | `toggle`, `checkmark`, `gallery`, `lab`, each with a scripted event trace and tests. |
| `lower/` | Pure: autoplay timeline to exact Core Animation keyframe tracks; replay test against `core`. |
| `macos/ca/` | Layer tree, native animations, sampler, presentation-layer measuring. |
| `macos/demo/` | Side-by-side window, headless snapshots, `--verify`. |

## Run

```sh
moon run dev.mbtx fetch-vendor                # clones opraying/mbt-objc2 at the pinned SHA
moon run dev.mbtx check                       # fmt, check, tests (native + js), .mbti drift
moon run dev.mbtx verify [example...]         # native and sampled layers vs core, headless
moon run dev.mbtx run checkmark --snapshot out.png --at 0.5   # headless PNG at t=0.5 (add --native for the native stage)
moon run dev.mbtx run toggle [--script] [--at T] [--seconds N] # window (pointer drives it)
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
