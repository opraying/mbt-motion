# mbt-motion design

Code-first motion graphics for Apple platforms. Scenes are written in MoonBit
next to app code, evaluated exactly by a pure core, and played by Core
Animation. This file is the contract between the packages; keep it current.

## Packages

| Package | Role |
| --- | --- |
| `core` (`@core`) | Pure (native + js). Model types, timeline compiler, springs, state machine, `Player`, `frame`, hit testing. No dependencies. |
| `motion` (`@motion`) | Authoring API: `Builder`, typed node/property/input/state handles. Re-exports the value types. |
| `examples` | Example scenes (toggle, checkmark) with scripted event traces and tests. |
| `lower` | Pure: autoplay timeline tracks to exact Core Animation keyframe tracks, live ops for the state machine, triggers and drives at each event (`Native`), plus the per-property native/sampler decision. |
| `macos/ca` | Layer tree (`Stage`), native animations and live ops (`Stage::apply`), sampler (`Stage::show`), presentation-layer measuring. |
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
| Fill | Paint | clear | solid: `fillColor` / text `foregroundColor`; gradient: `CAGradientLayer` (`colors`, `locations`, `startPoint`, `endPoint`) masked by the outline, stroke on a layer above |
| Stroke | Color | clear | `strokeColor` |
| StrokeWidth | Num | 0 | `lineWidth` |
| Dashes | Dashes | [] | `lineDashPattern` (same dash count throughout) |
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
in-flight value. They override from the fire on and hold their end values
until fired again, so a one-shot that ends away from its start never jumps
back.

Native lowering reads this model through `Player::parts(node, prop, t)`:
the property's base (`Still` value, `Timed` timeline from an origin, or
`Driven`) and its decaying blend offsets (`Decay`: delta, velocity,
blend), valid until the next event or exit-time pass
(`Player::next_pass`, `Player::advance_to`).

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

## Native lowering (`lower`)

`Native::new(scene)` splits every channel (a Core Animation key path of a
node's layer) into three groups:

- **Plan** (`Native::plan`, also `plan(scene)`): properties only the
  autoplay timeline writes, lowered once. Rotation, scale and anchor lower
  per node together; size and corner radius lower together as the outline.
  Tracks keep the nested-group timing: the key list is a
  `CAKeyframeAnimation` over the innermost domain, each repeat level wraps
  it in a `CAAnimationGroup`, the root domain is a span `[0, last key +
  0.25]` with fill both (Core Animation reads a finished animation 1e-6
  before its end, which would miss a spring's landing jump on the last key).
  A property in several loops gets one animation per track; a later track
  sits in a `From(begin)` group (fill forwards) and takes over there.
- **Live** (`Native::live`): channels the machine, drives or one-shots
  write. `Native::react(player, t)` returns an `Op` per live channel whose
  parts changed at `t`: a model value and animations in order (base first,
  overlays after). The base is the `Still` value (model, actions off), or
  the `Timed` timeline's tracks with their origin (a state timeline from
  entry, a one-shot from its fire). Each blend offset is an **additive**
  overlay decaying to zero on top: a tween is one keyframe segment from
  `delta` to 0 with the blend's ease as timing function (exact); a spring
  is the sum of its two closed-form modes (`delta` times the release from
  1, `velocity` times the release from velocity 1), each fitted. An
  interruption replaces the channel's animations with the new base and the
  new offset computed from the displayed value, so motion stays
  continuous. Channels Core Animation cannot add (colours, whose negative
  alpha deltas clamp; paths; gradients; dashes) instead get a fitted window
  of the composed value over the blend, above the base. `Visible` turning
  false during a blend is a discrete overlay until the blend ends. Number
  drives: a scrub without smoothing is the scrubbed timeline's animation
  paused at `x * duration` (speed 0, `timeOffset`); a set-property drive
  without smoothing sets the model value; with smoothing, a fitted window
  until it settles.
- **Sampled** (`plan.sampled`, each with its reason): what is left for
  `Stage::show`. Today: smoothed label text, dash count changes, gradients
  switching between linear and radial (or solids between differently shaped
  gradients), clipped cubics with no timing function, and replicated nodes
  of replicators that cannot be native.

Fitting (`fit`) keys a function of time with cubic Hermite segments (timing
control points at x = 1/3 and 2/3, so the curve's x is time and y matches
the function's slopes) where it moves along one direction, linear
otherwise, halving until it is within `tolerance(channel)` (5e-4 of the
split step: 1e-3 pt, 1e-5 for colours and radians) at checked points.
Spring tweens in timelines are fitted the same way from the closed form, up
to the left limit at the segment end. Every segment is then cut exactly and
split until it moves at most 2 pt / 0.02 rad / 0.02 colour (Core Animation
snaps within ~1e-3 of a segment end).

Path morphs: Core Animation interpolates on-curve points linearly but each
control point in polar form about its on-curve point (angle the short way,
length linear; a zero handle points at the next control point; measured
on macOS, modelled by `ca_mix`). Morph keyframes are split until that
stays within tolerance of the exact linear morph.

Replicators without anything machine-written below them (and not nested)
become a `CAReplicatorLayer`: `instanceCount`, `instanceTransform` (one
step, pivoting about the anchor like the core), `instanceDelay`,
`instanceColor` and its offsets; copy 0 is a real layer animated like any
node, the other copies are drawn by the render server. Other replicators
expand to one layer per copy (a copy's layer has anchor (0, 0), position
(0, 0) and its full local matrix as its transform) and are sampled.

Colours are created in extended sRGB, so spring overshoot past 0..1
survives keyframes (alpha still clamps).

## Stage, demo and verification (`macos`)

`Stage` makes one layer per frame node (key = node name, `name#i` for
copies). `Stage::new(scene, native=n)` builds native replicators and
`Stage::start(player)` adds the plan and the live ops at time 0;
`Stage::apply(native.react(player, t))` after every event and exit-time
pass. `Stage::show(frame)` sets every channel from `lower.expected`
except channels owned natively. A shape whose fill is ever a gradient
(`gradient_nodes`) draws it with a `CAGradientLayer` sublayer masked by the
outline and strokes on a shape sublayer above it (solid fills there are
one-colour gradients). `demo --verify` plays each example's script
through the native stage, seeks the clock to many times (also just after
every event: mid-blend, mid-interruption), applies the sampler and compares
every presentation layer with the core frame (native channels separately,
native replicator layers structurally); tolerances: position/size/outline
0.01 pt, transform/opacity/colour/trim 1e-4, line width 1e-3, shadow 0.01.
`demo --snapshot out.png --at T` renders the sampler headless; with
`--native` it draws the native stage's presentation layers (offscreen
window, as verify; `renderInContext` ignores replicator instance colour and
delay).
