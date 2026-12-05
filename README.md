# mbt-motion

Motion-graphics scenes in MoonBit, compiled to native Core Animation on macOS.

A scene is [motionir](../motionir)'s IR: the same JSON (`SceneIR` in
`motionir/src/ir.ts`), with nodes, bindings, clocks and inputs as records keyed
by id, unions tagged by `kind`, and `time` as the global clock. Scenes
written with motionir's builder can be saved with `encodeScene` and loaded here.

## Layout

| Path | What |
| --- | --- |
| `core/` | Pure MoonBit (native + js): IR types, JSON decoding with path-named errors, evaluator (`value`, `frame`). |
| `core/fixtures/` | motionir's own frame values for 6 scenes, made by `scripts/fixtures.ts`. |
| `lower/` | Pure: turns a scene into Core Animation keyframe tracks; a replay test checks them against `core`. |
| `macos/ca/` | Core Animation backend: layer tree, native animations, sampler mode, presentation-layer checks. |
| `macos/demo/` | Window with native (left) and sampler (right) side by side; `--verify` mode. |
| `io/` | Reads text files on native and js (fixtures, scene paths). |

## Run

```sh
moon run dev.mbtx fetch-vendor        # clones opraying/mbt-objc2 at the pinned SHA
moon run dev.mbtx check               # fmt, check, tests (native + js), .mbti drift
moon run dev.mbtx run [scene.json]    # demo window; default core/fixtures/launch.json
moon run dev.mbtx verify [scene.json] # native vs core at ~330 times per scene
```

`run` also takes `--seconds N` to quit after N seconds. To refresh fixtures:
`cd ../motionir && bun ../mbt-motion/scripts/fixtures.ts`.

## How it lowers

- Each clock in a binding's chain becomes one timing level: a span is
  `beginTime`/`duration` with fill both, a loop repeats forever. The key list
  is a `CAKeyframeAnimation` on the innermost clock; outer clocks wrap it in
  nested `CAAnimationGroup`s. This is exact for any nesting, infinite loops
  included, which flattening to absolute times is not.
- Cubic eases become timing functions; a cubic cut by the clock's range is
  re-normalised exactly. Steps are two keyframes at one time; `visible` and
  `content` use discrete mode.
- Rect and ellipse outlines animate as paths. Where canvas clamps a corner
  radius, the outline bends, so the bend becomes a keyframe.
- Core Animation snaps a keyframe segment to its end value within about 1e-3
  of its length, so segments are split (exactly) until each moves at most 2 pt,
  0.02 rad or 0.02 in colour/opacity.

## Not supported yet

- Choice events, interrupted transitions, range changes: inputs keep their
  initial value. Proofs, checks, queries and solving are out of scope.
- Images are not drawn; holes draw nothing.
- Text uses `CATextLayer` in a fixed wide box: glyph metrics differ from the
  canvas renderer and text size is not rendered.
- A rect whose size and radius animate on different keyframes falls back to the
  sampler (its outline is not linear between keyframes).
- A stroke width animated through 0 with a visible colour shows Core
  Graphics' hairline at 0.
- At the exact instant of a key, a discrete value can differ by float rounding.
