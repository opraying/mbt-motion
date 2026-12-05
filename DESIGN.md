# mbt-motion design

Code-first motion graphics for Apple platforms. Scenes are written in MoonBit
next to app code, evaluated exactly by a pure core, and played by Core
Animation. This file is the contract between the packages; keep it current.

## Packages

| Package | Role |
| --- | --- |
| `core` (`@core`) | Pure (native + js). Model types, timeline compiler, springs, state machine, `Player`, `frame`, hit testing. No dependencies. |
| `motion` (`@motion`) | Authoring API: `Builder`, typed node/property/input/state handles. Re-exports the value types. |
| `svg` (`@svg`) | Pure (native + js). SVG import into a `Builder`: parser, path data with arcs, gradients, id handles. |
| `examples` | Example scenes (toggle, checkmark, gallery, onboarding) with scripted event traces and tests. |
| `lower` | Pure: autoplay timeline tracks to exact Core Animation keyframe tracks, plus the per-property native/sampler decision. |
| `macos/ca` | Layer tree (`Stage`), native animations, sampler (`Stage::show`), CoreText text measuring, presentation-layer measuring. |
| `macos/demo` | Side-by-side window (native+sampler hybrid left, pure sampler right), pointer input, `--verify`. |

No external packages beyond mbt-objc2 (macOS only). opraying/taffy (layout
helpers), opraying/reactive (binding inputs to app signals) and
opraying/ui-native (a `MotionView` widget) are the intended integration points;
none is needed by the core.

## Scene model (`@core.Scene`)

A scene is a tree of nodes (`nodes[0]` is the root group), each with *base
values* for its properties, plus one autoplay timeline, inputs, state machine
layers, drives, listeners and trigger one-shots. Node ids are array indices.

Geometry follows Core Animation exactly. A node's local space is
`[0, w] x [0, h]` (its `size`), y down. `anchor` is a unit point in that box;
`position` is where the anchor sits in the parent's local space. Local matrix:
`T(position) R(rotation) S(scale_x, scale_y) T(-anchor * size)`. Children are
drawn in the parent's local space. A rect/ellipse fills its box; a path is drawn
in local coordinates as given (size defaults to 0, so path coordinates are
relative to `position`).

Node kinds: `Group`, `Rect` (corner radius, clamped to half the shorter
side), `Ellipse`, `Path`, `Text(TextStyle)` (font family, size, weight
100..900, alignment within the box), `Image(name)` (asset name, drawn into
the box), `Replicator(Replicator)`. Static per node: `children`, line
`cap`/`join`, `z` (siblings sort by z, stable), `mask` (node id of a
mask subtree drawn in this node's local space, alpha-masks it), `clip`
(clip to the box, rounded by corner radius for rects).

Replicator: `count` instances of its children. Instance `i` is transformed
by the instance transform (offset, rotation, scale; about the replicator's
anchor) applied `i` times, evaluated at time `t - i * delay`, and tinted by
`color + i * color_step` (clamped), multiplied into fill, stroke and text
colours and alpha. Frame keys of instances are `name#i`.

### Properties

| Prop | Value | Default | Core Animation |
| --- | --- | --- | --- |
| Position | Vec | (0, 0) | `position` |
| Anchor | Vec (unit) | (0.5, 0.5) | `anchorPoint` |
| Rotation | Num, degrees | 0 | `transform.rotation.z` (radians) |
| ScaleX / ScaleY | Num | 1 | `transform.scale.x/y` |
| Opacity | Num | 1 | `opacity` |
| Visible | Flag | true | `hidden` (discrete) |
| Size | Vec | (0, 0) | `bounds.size`; rect/ellipse also `path` |
| CornerRadius | Num | 0 | rect `path` (outline keyframes, clamp bends become keys) |
| Fill | Paint | clear | solid: `fillColor` / text `foregroundColor`; gradient: `CAGradientLayer` masked by the shape (sampler only) |
| Stroke | Color | clear | `strokeColor` |
| StrokeWidth | Num | 0 | `lineWidth` |
| Dashes | Dashes | [] | `lineDashPattern` (sampler only) |
| DashPhase | Num | 0 | `lineDashPhase` |
| TrimStart / TrimEnd | Num 0..1 | 0 / 1 | `strokeStart` / `strokeEnd` |
| ShadowColor | Color | black | `shadowColor` |
| ShadowOpacity | Num | 0 | `shadowOpacity` |
| ShadowRadius | Num | 0 | `shadowRadius` |
| ShadowOffset | Vec | (0, 0) | `shadowOffset` |
| Content | Text | "" | text `string` (discrete) |
| Shape | Path | empty | path `path` (morph: same structure only) |

Values (`@core.Value`): `Num`, `Vec`, `Color` (straight sRGB RGBA 0..1),
`Paint` (`Solid` | `Linear(start, end, stops)` | `Radial(center, radius,
stops)`, points in unit box space as `CAGradientLayer`), `Path`, `Flag`,
`Text`, `Dashes`. Every continuous value flattens to components and
interpolates componentwise. A solid paint mixes with a gradient by becoming a
gradient of one colour; gradients with different stop counts pad the shorter
with its last stop. Paths interpolate only with the same structure (contours,
closed flags, segment kinds); `Path::compatible(a, b)` makes any two paths
compatible (lines become cubics, the shorter contour is subdivided, missing
contours collapse to a point). Incompatible values and `Visible`/`Content`
switch as soon as the segment starts (or at its end with `Hold`).

## Time

A `Clip` is a tree: `Tween(node, prop, from?, to, duration, ease)`,
`Wait(d)`, `Seq`, `Par`, `Stagger(clips, each)`, `Loop(clip, count?,
autoreverse)` (`None` = forever), `Delay(d, clip)`. `compile` turns a clip
into a `Timeline`: one `Track` per (node, prop, loop occurrence), each with
keys in its innermost domain and a chain of `Repeat(begin, period, count,
autoreverse)` levels, outermost first.

- A tween without `from` starts from the previous tween's `to` in the same
  domain, else from the previous track of that property, else from `Start`:
  the property's value when the timeline starts playing.
- Reading a repeat level: `y = x - begin`; before begin 0; after
  `count` cycles it holds the end (`period`, or 0 when autoreversing); else
  `y mod period`, mirrored on the back half of an autoreversing cycle. This is
  exactly a `CAAnimationGroup` with `beginTime`, `duration`,
  `repeatCount`, `autoreverses`, `fillMode = both`.
- Two tweens of one property may not overlap in one domain (compile error).
  When a property has tracks in several domains, the later-starting track
  takes over from its first tween's start.
- Keys hold before the first and after the last. A key's ease shapes the
  segment to the next key.

Eases: `Linear`, `Hold` (jump at the end), `Bezier(x1, y1, x2, y2)`, named
cubic presets (`In`, `Out`, `InOut`, `InSine`..`InOutBack`, see
`Ease::bezier`), `Spring(Spring)`. A spring is a damped harmonic oscillator
(`stiffness`, `damping`, `mass`, initial `velocity`), solved in closed
form (under-, critically and over-damped), or built from
`Spring::with_bounce(duration, bounce)` (SwiftUI's mapping). In a tween a
spring runs on real seconds from the segment start and lands exactly on the
target at the segment end; the builder makes spring tweens last
`Spring::settling` by default so that landing is invisible.

## State machine

Inputs: `Bool`, `Number(min, max, init, smooth?)`, `Trigger`,
`Choice(cases, init)`. Actions: set/toggle a bool, set a number (clamped),
set a choice, fire a trigger.

Layers run in parallel, each with states, an initial state and transitions.
A state sets property targets (`set`) and/or plays a timeline (`play`;
loop it with `Loop`). A transition has `from` (`None` = any state),
`to`, conditions (all must hold), optional exit time `after` (seconds the
`from` state must have been active) and a blend `(duration, ease)`; a spring
ease blends by physics and ignores the duration.

Evaluation is a pure function of `(scene, events, t)`. Events are
`(at, Act(action))` or `(at, Pointer(Move|Press|Release, x, y))`, processed
in order; an instant is processed as: pointer hit test and listener actions,
then actions, then one *pass*. A pass visits layers in order; each takes the
first eligible transition (specific `from` before any-state, declared order),
repeating up to 8 times per layer; a transition to the current state is taken
only when it consumes a trigger (restart). Triggers are true for the whole
pass, then cleared. Exit-time transitions also fire at exactly
`entered + after` when their conditions hold. Time 0 runs one pass.

Composition per property, lowest first: base value, autoplay timeline, layers
in order, drives, trigger one-shots. A layer's output for a property is the
active state's value (its timeline track, else its `set` target) or, if the
state does not touch it, the value from below.

Blending (no jumps): when a layer switches state at `tc`, every property
either state touches gets an offset `o = current(tc) - target(tc)` (and for
springs a velocity `v = current'(tc) - target'(tc)`, central difference
h = 1e-4). Afterwards `value(t) = target(t) + offset(t - tc)`: a tween
offset is `o * (1 - ease(s / d))`, a spring offset is the oscillator from
`(o, v)` to 0. An interruption computes the new offset from the displayed
value, so motion continues from the in-flight value and velocity. This is the
additive-animation model; it lowers to `additive = true` animations of the
offset on top of the new model value. Discrete values switch at `tc`,
except `Visible` turning false, which waits for the blend to end. A state
timeline's `Start` values are the values below the layer at entry.

Drives: a number input maps through its range to `x in [0, 1]` (smoothed by
the input's `smooth` blend when set, with spring overshoot kept) and
either sets a property to `mix(at_min, at_max, ease(x))`, scrubs a timeline
to `x * duration`, or formats text content.

Listeners: `(node, Enter|Leave|Down|Up|Click, actions)`. A pointer event hits
a node when it is visible and the point falls in its shape (rect with radius,
ellipse, path fill by non-zero winding or within half the stroke width of its
outline, box for text/image, any descendant for groups) using the frame at the
event time. Click = Down then Up on the same node.

One-shots: firing a trigger plays its one-shot timelines from the fire time;
`Start` is the displayed value at the fire, so a restart continues from the
in-flight value. They override while running, then release (end them where
they started).

## Frame

`Player::frame(t)` / `frame(scene, events, t)` returns nodes parents
first, siblings by z, each with: key, node id, parent index, instance,
local and world matrix, local and world opacity, effective visibility, all
resolved property values, tint, and mask/clip info; plus the active state of
every layer and every input value.

## Authoring API (`@motion`)

```moonbit
let s = @motion.scene(width=120, height=72)
let track = s.rect(size=(96, 56), radius=28, at=(60, 36), fill=Solid(grey))
let knob = s.circle(radius=24, at=(32, 36), fill=Solid(white),
  shadow=@motion.shadow(opacity=0.25, radius=4, y=2))
let on = s.bool("on")
let flip = s.layer("switch")
let off_ = flip.state("off", set=[knob.position.set((32, 36))])
let on_ = flip.state("on", set=[knob.position.set((88, 36)), track.fill.set(Solid(green))])
flip.transition(off_, on_, when=[on.is_true()], ease=@motion.spring(bounce=0.3))
s.listen(track, Click, [on.toggle()])
s.play(knob.opacity.to(1, from=0, dur=0.3))
let scene = s.build()
```

- Every node handle exposes typed properties (`Prop[T]`): `position`,
  `anchor`, `rotation`, `scale` (both axes), `scale_x`, `scale_y`,
  `opacity`, `visible`, `size`, `radius`, `fill`, `stroke`,
  `stroke_width`, `dashes`, `dash_phase`, `trim_start`, `trim_end`,
  `shadow_color`, `shadow_opacity`, `shadow_radius`, `shadow_offset`,
  `content`, `shape`. `p.to(v, dur?, ease?, from?, delay?)` is a `Clip`;
  `p.set(v)` is a state target.
- Clips compose with `seq`, `par`, `stagger`, `wait` and the methods
  `then`, `delay`, `repeat(times?, reverse?)`.
- Inputs are typed handles (`BoolInput`, `NumberInput`, `TriggerInput`,
  `ChoiceInput`) whose methods make conditions (`is_true`, `above`,
  `fired`, `equals`) and actions (`set`, `toggle`, `fire`). States are
  `State` handles bound to their layer; mixing layers aborts at build.
- Components are plain functions taking the `Builder` and returning handles.
- `build()` validates (unique names, path morph compatibility, overlapping
  tweens, state/layer ownership) and aborts with a message on misuse.

## Text measuring

`@core.Measure` is a pure trait: `text(content, TextStyle) -> TextMetrics`
(`width`, `ascent`, `descent` of one line). `@core.Estimate` is the fallback
(0.6 em per character, 1.3 em line) used by tests and the JS target.
`Builder::text` without a `box` sizes the node with the builder's measure
(`@motion.scene(measure=...)`) and marks it `auto_size`;
`Scene::measure_text(measure)` re-fits every auto-sized text node to its
base content (a later `content` tween does not resize the box).
`text_origin(measure, content, style, box)` is the left/top of the line in
its box: x by alignment (left 0, centre `(w - width) / 2`, right `w - width`),
y centred on the measured line height.

`macos/ca` implements it as `CoreTextMeasure` (`CTLine` typographic bounds of
the font the stage draws with, cached per style and content). The demo calls
`scene.measure_text(CoreTextMeasure)` before building the player and the
stage; `Stage` places each text line with `text_origin`: it left-aligns the
`CATextLayer` and shifts its `bounds.origin` by the origin, so the sampler and
snapshots are exact. While the string is animated natively the horizontal
offset is left to `alignmentMode` (the string changes behind the sampler) and
only the vertical offset applies.

## SVG import (`svg`)

`@svg.import_svg(builder, source, name?, parent?, at?, size?, prefix?, clip?)`
turns an SVG string into nodes and returns an `Svg`:
`node(id)` / `find(id)` (typed node handles by SVG `id`, named `prefix + id`),
`home(id)` (authored position, to animate relative to), `ids()`, `root`,
`size` and `warnings`. Misuse never aborts at import; unknown features add a
warning.

- Elements: `svg` (viewBox fitted into `size` or width/height, meet, centred),
  `g`/`a`, `rect` (`rx`/`ry`), `circle`, `ellipse`, `line`, `polyline`,
  `polygon`, `path` (M L H V C S Q T A Z, relative forms, implicit repeats,
  arcs as cubics of at most a quarter turn), `defs` with `linearGradient` /
  `radialGradient` (stops, `href` chains, both units, `gradientTransform`).
- Properties (attributes or `style`, inherited down groups): `fill`, `stroke`,
  `stroke-width`, `opacity`, `fill-opacity`, `stroke-opacity`,
  `stroke-linecap`, `stroke-linejoin`, `stroke-dasharray`/`-dashoffset`,
  `color`/`currentColor`, `display`, `visibility`, `transform` (matrix,
  translate, scale, rotate, skewX, skewY).
- Mapping: one node per element. Every node's box is its content bounds and
  its anchor the box centre, so a leaf rotates and scales about itself:
  `position = T_e(bounds origin + size / 2)`, with `T_e` the element's
  transform decomposed into rotation and (signed) scale. A transform with skew
  (or a collapsed one) is baked into the geometry of the element and its
  descendants, which become path nodes (stroke width scaled by
  `sqrt(|det|)`). Rect nodes are used for plain/round-cornered rects,
  ellipse nodes for circles and ellipses; paths, lines, polygons, elliptical
  corners and non-miter joins use path nodes.
- Approximations and unsupported (each warns): `text`, `image`, `use`,
  `symbol`, `clipPath`, `mask`, `filter`, `pattern`, `marker`, CSS `<style>`,
  animation elements; `fill-rule: evenodd` (drawn nonzero); radial focal
  points; `spreadMethod` other than pad; gradient strokes (first stop colour);
  skewing `gradientTransform` on radial gradients; nested `svg` viewBoxes;
  group `opacity` multiplies into the children (no isolated group).

## Native lowering (`lower`)

Only autoplay timeline tracks lower; everything the machine, drives or
one-shots touch is drawn by the sampler (`Stage::show` each tick sets model
values with actions disabled). Per (node, prop) the plan chooses native when:
the property has one track, no segment uses a spring, the property is in the
table above with a native key path, and fills are solid throughout. Rotation,
scale and anchor lower per node together; size and corner radius lower
together as the outline. Tracks keep the nested-group timing: the key list is
a `CAKeyframeAnimation` over the innermost domain, each repeat level wraps it
in a `CAAnimationGroup`, the root domain is a span `[0, last key]` with
fill both. Cubic segments are cut exactly and split until each moves at most
2 pt / 0.02 rad / 0.02 colour (Core Animation snaps within ~1e-3 of a segment
end).

Not lowered yet (sampler): springs, gradients, dashes, multi-track
properties, path morphs, replicators, the state machine. Masks and clip are
static layer setup. Notes for the native backend:

- Path morphs: Core Animation does not interpolate rotating cubic control
  points linearly (endpoints exact, tangents off by ~0.1 pt on the gallery
  morph), so they need dense keyframes or another approach.
- Replicators are expanded to one layer per copy; a copy's layer has anchor
  (0, 0), position (0, 0) and its full local matrix (`NodeFrame::matrix`,
  which includes the instance transform) as its transform. Native lowering
  should use `CAReplicatorLayer` (instanceTransform, instanceDelay,
  instanceColor and its offsets map 1:1).
- State machine: set the model value to the new target and add an
  `additive` animation of the offset (tween: keyframes of
  `delta * (1 - ease)`; spring: `CASpringAnimation` from `delta` with the
  computed velocity).

## Stage, demo and verification (`macos`)

`Stage` makes one layer per frame node (key = node name, `name#i` for
copies). `Stage::show(frame)` sets every channel from `lower.expected`
except channels animated natively. Gradient fills are a `CAGradientLayer`
sublayer masked by the outline (it covers the inner half of a stroke).
`demo --verify` seeks the native clock, applies the sampler and compares
every presentation layer with the core frame (native tracks separately);
tolerances: position/size/outline 0.01 pt, transform/opacity/colour/trim 1e-4,
line width 1e-3, shadow 0.01. `demo --snapshot out.png --at T` renders
headless.
