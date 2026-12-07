# mbt-motion design

Code-first motion graphics for Apple platforms. Scenes are written in MoonBit
next to app code, evaluated exactly by a pure core, and played by Core
Animation. This file is the contract between the packages; keep it current.

## Packages

| Package | Role |
| --- | --- |
| `core` (`@MotionCore`) | Pure (native + js). Model types, timeline compiler, springs, state machine, `Player`, `frame`, hit testing. No dependencies. |
| `motion` (`@Motion`) | Authoring API: `Builder`, typed node/property/input/state handles. Re-exports the value types. |
| `svg` (`@MotionSvg`) | Pure (native + js). SVG import into a `Builder`: parser, path data with arcs, gradients, id handles. |
| `examples` | Example scenes (the showcase: pin-drop, weather, hold-to-delete, record-button, like-button, toggle; plus checkmark, loader-to-result, tab-bar, progress-ring, voice-orb, glass-card, onboarding and the gallery and lab test scenes) with scripted event traces and tests. |
| `lower` | Pure: autoplay timeline tracks to exact Core Animation keyframe tracks, live ops for the state machine, triggers and drives at each event (`Native`), plus the per-property native/sampler decision. |
| `apple/ca` | Layer tree (`Stage`), native animations and live ops (`Stage::apply`), sampler (`Stage::show`), Metal shader nodes, CoreText text measuring, presentation-layer measuring. |
| `apple/demo` | Side-by-side window (native+sampler hybrid left, pure sampler right), pointer input, `--verify`. |
| `apple/bench` | Main-thread stall benchmark: native vs sampler, frames captured off the main thread (CARenderer headless, ScreenCaptureKit with `--visible`). |
| `apple/preview` | Authoring preview: transport, scrubber, generated input controls, state readout, hot reload. |
| `widget` (`@MotionWidget`) | Pure (native + js). `Controller` (playback, inputs, callbacks), fit math, loop override and Reduce Motion policy. |
| `hosts/ui-native/motionview` | `MotionView` for opraying/ui-native: `motion_view` and `MotionHost` (AppKit). |
| `hosts/ui-native/uidemo` | Settings screen as a ui-native app (switch and badge are MotionViews), headless `--snapshot`. |

The core depends on nothing. `apple/ca` needs mbt-objc2 (Metal for shader
nodes, whose MSL is generated at build time by `dev.mbtx shaders`);
`hosts/ui-native/motionview` adds opraying/ui-native (pinned by `fetch-vendor`, the same
SHAs as sendpoint-mbt). opraying/taffy and opraying/reactive remain intended
integration points.

## Scene model (`@MotionCore.Scene`)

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
the box), `Replicator(Replicator)`, `Shader(Shader)` (a GPU fragment shader
filling the box; see Shader nodes). Static per node: `children`, line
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
| Uniform(k) | Num/Vec/Color | its declared `init` | shader uniform `k` (sampled, GPU) |

Values (`@MotionCore.Value`): `Num`, `Vec`, `Color` (straight sRGB RGBA 0..1),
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

## Authoring API (`@Motion`)

```moonbit
let s = @Motion.scene(width=120, height=72)
let track = s.rect(size=(96, 56), radius=28, at=(60, 36), fill=Solid(grey))
let knob = s.circle(radius=24, at=(32, 36), fill=Solid(white),
  shadow=@Motion.shadow(opacity=0.25, radius=4, y=2))
let on = s.bool("on")
let flip = s.layer("switch")
let off_ = flip.state("off", set=[knob.position.set((32, 36))])
let on_ = flip.state("on", set=[knob.position.set((88, 36)), track.fill.set(Solid(green))])
flip.transition(off_, on_, when=[on.is_true()], ease=@Motion.spring(bounce=0.3))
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

`@MotionCore.Measure` is a pure trait: `text(content, TextStyle) -> TextMetrics`
(`width`, `ascent`, `descent` of one line). `@MotionCore.Estimate` is the fallback
(0.6 em per character, 1.3 em line) used by tests and the JS target.
`Builder::text` without a `box` sizes the node with the builder's measure
(`@Motion.scene(measure=...)`) and marks it `auto_size`;
`Scene::measure_text(measure)` re-fits every auto-sized text node to its
base content (a later `content` tween does not resize the box).
`text_origin(measure, content, style, box)` is the left/top of the line in
its box: x by alignment (left 0, centre `(w - width) / 2`, right `w - width`),
y centred on the measured line height.

`apple/ca` implements it as `CoreTextMeasure` (`CTLine` typographic bounds of
the font the stage draws with, cached per style and content). The demo calls
`scene.measure_text(CoreTextMeasure)` before building the player and the
stage; `Stage` places each text line with `text_origin`: it left-aligns the
`CATextLayer` and shifts its `bounds.origin` by the origin, so the sampler and
snapshots are exact. While the string is animated natively the horizontal
offset is left to `alignmentMode` (the string changes behind the sampler) and
only the vertical offset applies.

## SVG import (`svg`)

`@MotionSvg.import_svg(builder, source, name?, parent?, at?, size?, prefix?, clip?)`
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
  until it settles. A discrete channel driven through smoothing (a label's
  `string` formatted from a smoothed number, a flag) cannot be fitted:
  it gets a discrete window instead (`bake_discrete`), a
  `CAKeyframeAnimation` in discrete calculation mode whose key times are
  every instant the shown value changes over the blend (scanned at 1 ms,
  each change halved down to 1e-9 s; "41%" to "42%" is one key). The
  window lasts until the smoothed input is within 1e-9 of its range from
  its target; the model holds the final value. An interruption lowers a
  new window from the displayed (smoothed) value, like any live op.
- **Sampled** (`plan.sampled`, each with its reason): what is left for
  `Stage::show`. Today: dash count changes, gradients
  switching between linear and radial (or solids between differently shaped
  gradients), clipped cubics with no timing function, and replicated nodes
  of nested replicators.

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

Replicators that are not nested become a `CAReplicatorLayer`:
`instanceCount`, `instanceTransform` (one step, pivoting about the anchor
like the core), `instanceDelay`, `instanceColor` and its offsets; copy 0
is a real layer animated like any node, the other copies are drawn by the
render server. Copy i shows copy 0's animations `i * delay` earlier, which
is the core's rule (a copy's subtree is read at `t - i * delay`), state
machine included, as long as copy 0's animations still describe the past:
so live ops on copy 0 of a delayed replicator are applied without removing
anything (`Stage::apply_lagged`). Each op becomes one `CAAnimationGroup`
per target from the event on (fill forwards): the op's model value as a
non-additive constant first (it replaces everything older), then its
animations, times relative to the group. The model is set only by the
first op; a group is removed once the next one began more than the last
copy's lag ago. Nested replicators expand to one layer per copy (a copy's
layer has anchor (0, 0), position (0, 0) and its full local matrix as its
transform) and are sampled.

Colours are created in extended sRGB, so spring overshoot past 0..1
survives keyframes (alpha still clamps).

## Stage, demo and verification (`macos`)

`Stage` makes one layer per frame node (key = node name, `name#i` for
copies). A text node whose string is native (live or plan) is a glyph
layer: a plain layer showing its fill as `backgroundColor` through a mask
whose `contents` is the line rendered once per string (a `CATextLayer`
with the same font, size and weight drawn with `renderInContext` at the
stage scale, placed in the box by `@MotionCore.text_origin` per string, white
glyphs so alpha is coverage; cached per node, box and string). The
`string` channel animates the mask's `contents` with the same discrete
keyframes, so a change is an image swap in the render server. `Stage::new(scene, native=n)` builds native replicators and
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
native replicator layers structurally, and each delayed copy i by moving
the clock to `t - i * delay` and comparing copy 0's native channels with
the core's copy i, skipping a copy whose time sits on a jump of the core's
value); tolerances: position/size/outline
0.01 pt, transform/opacity/colour/trim 1e-4, line width 1e-3, shadow 0.01.
Strings and flags must match exactly (a glyph layer's string is the one
its presented contents image was rendered from). For discrete windows (smoothed
labels) verify replays the script through a second, pure `Native` to
collect every change instant and also checks 0.2, 1 and 4 ms either side
of each and midway between neighbours; times within 0.1 ms of an instant
are skipped (key times are single precision in Core Animation, so the
exact instant may round either way). Its `text:` line counts them.
`demo --snapshot out.png --at T` renders the sampler headless; with
`--native` it draws the native stage's presentation layers (offscreen
window, as verify; `renderInContext` ignores replicator instance colour and
delay).

### Film recordings (`tools/film/film`)

`dev.mbtx film [example...]` records each example (all of `@MotionExamples.all()`
by default) to `docs/film/<name>.webp` and `.mp4` with
[mbt-film](https://github.com/saiashirwad/mbt-film). Frame i is scene time
i / fps (60 by default, `FILM_FPS` and the other `FILM_*` variables
apply): the sampler sets every layer to `Player::frame(t)` with no native
animation attached, so output does not depend on wall-clock time and is
byte-identical between runs. The layer tree is drawn with `renderInContext`
into the bitmap that `Camera::from_renderer` hands to the draw callback; no
window is created. The script is replayed into one `Player`: pointer events
become a cursor that glides to each target (arriving at the event time, with
a ring for 0.25 s after a press); other events show a caption of the inputs
they changed (diffed in a second player), for 1 s. Recording length is
`max(cycle, last pointer event + 0.8, last caption + 1)`, capped at 10 s.
The stage is built with `offscreen=true`, so shader nodes render into their
layer contents (as in `--snapshot`) and appear in the frames; text is placed
with CoreText measuring. WebP quality is 85, lowered per example
(`webp_quality` in `tools/film/film/main.mbt`) where frames compress poorly so
each file stays under about 1.5 MB; `FILM_WEBP_QUALITY` overrides it.

mbt-film is vendored at a pinned SHA (`vendor_repos` in `dev.mbtx`, with the
`mbt-ui-native` chain its module depends on; `moon.work` lists the members).
The pinned commit is on the mbt-film branch `from-renderer-camera` (adds
`Camera::from_renderer` and `Camera::tick(click~)`) and has to be pushed
before CI can fetch it.

### Stall benchmark (`apple/bench`)

The library's claim: natively lowered animations keep playing while the
app's main thread is blocked; per-frame sampling (how Rive- and
Lottie-style runtimes play on Apple platforms, and our pure sampler)
freezes. `moon run dev.mbtx bench [example]` (like-button by default)
plays the example's first interaction (its script up to the first pointer
release, e.g. the like click), blocks the main thread with a 500 ms busy
loop 50 ms later (`--stall-at`, `--stall-ms`), and reports, per mode
(`native`: lowering plus the sampler for what stays sampled; `sampler`:
every layer set from the core frame each 60 Hz tick), the number of
distinct frames during the stall, the longest interval with no change, and
an 11-frame PNG strip over the stall plus 100 ms either side
(`_build/bench/<example>-<mode>-<source>[-control].png`). Each mode also
runs as a control with the same window of scene time and the main thread
free (`--no-stall`).

Reading presentation layers would prove nothing: their values are computed
from animation timing on read, not from composited frames. Frames are
taken instead, by `capture.m` on threads that never enter MoonBit (the
MoonBit runtime and objc2's global lock stay on the main thread; MoonBit
calls the capture only before and after the stall):

- **Headless (default, what CI or an agent may run)**: a `CARenderer`
  owns the stage's root layer (no window, nothing on screen) and renders
  the committed layer tree into a Metal texture at 60 Hz from a background
  queue, at the current media time. It is Core Animation's own renderer
  evaluating exactly what the app committed. *Proves*: what was committed
  before the stall is enough for Core Animation to produce changing frames
  during it without the main thread (native), and the sampler commits
  nothing during it. *Does not prove*: that the WindowServer composited
  and the display presented those frames (no window, no vsync, no
  compositing of other windows); timing is the capture thread's 60 Hz
  clock.
- **`--visible` (opt-in, run by the owner, needs Screen Recording
  permission for the terminal)**: the scene is shown at 2x in a real
  titled window, and ScreenCaptureKit streams that window
  (`SCContentFilter` on the window, up to 120 fps, no cursor). Only
  frames with status `complete` (new content) are kept, stamped with
  their `SCStreamFrameInfoDisplayTime`, on the same host clock as
  `CACurrentMediaTime`. *Proves*: what the WindowServer actually
  composited for the window during the stall. *Limits*: frames are
  delivered to an in-process dispatch queue (not the main thread); if
  delivery were starved, frames would be dropped, which can only undercount
  the native mode; capture rate is bounded by the display refresh.

Results (headless, Apple silicon, 500 ms stall):

| Example | Mode | Distinct frames in stall | Longest frozen | Control (main thread free) |
| --- | --- | --- | --- | --- |
| like-button | native | 30 / 30 | 20 ms | 30 / 30, 21 ms |
| like-button | sampler | 1 / 30 | 492 ms | 30 / 30, 20 ms |
| progress-ring | native | 30 / 30 | 20 ms | 30 / 30, 20 ms |
| progress-ring | sampler | 1 / 30 | 498 ms | 30 / 30, 21 ms |

The one sampler frame is the last tick's commit landing just after the
stall began. In native mode nothing in these two strips freezes any more:
like-button's burst dots and sparks are a `CAReplicatorLayer` (see
"Native lowering") and progress-ring's percentage is a glyph layer.

Every interactive example, headless, native mode, 500 ms stall 50 ms after
its first pointer release (checkmark at `--stall-at 0.1`: its first
release is after the animation ends, so the default window is static in
every mode):

| Example | Distinct frames in stall | Frozen in the native strip |
| --- | --- | --- |
| pin-drop, weather, hold-to-delete, record-button, toggle, like-button, loader-to-result, tab-bar, progress-ring, onboarding, lab | 30 / 30 | nothing |
| checkmark (`--stall-at 0.1`) | 30 / 30 | nothing |
| voice-orb, glass-card | 30 / 30 | the shader's pixels |

The sampler mode shows 1 / 30 for all of them. Shader nodes stay
per-frame by design: our process encodes their Metal draws with uniforms
from the core frame each tick, so during a stall their pixels hold the
last drawn image while native channels of the same and other layers
(transforms, opacity, rings) keep moving, which is why their frame count
stays at 30. What remains sampled (nested replicators, dash count changes,
radial/linear gradient switches, clipped cubics without a timing
function) is not used by any example.

**Text is not compositor-native.** `CATextLayer` returns YES from
`needsDisplayForKey:@"string"`, so a `string` keyframe animation is
applied by re-drawing the presentation layer in-process, on the main
thread, every frame while it runs (measured with a probe: a
`CATextLayer` subclass logging `drawInContext:` and a `CARenderer`:
with the main run loop turning, the drawn string follows the keyframes and
`drawInContext:` runs on the main thread at every turn, changed or not;
with the run loop not turning, the rendered text never changes although
`presentationLayer.string` does). That is why labels with a native string
are glyph layers: every string the label can show is rasterised when its
animation is built, and the keyframes swap `contents` images.

A Rive comparison could run later through the same harness: host a
Rive view (rive-ios / rive-runtime on Apple) in the bench window, fire
the same click through its state machine input, and capture with
`--visible`. rive-ios drives its view from a display link on the main
run loop, so the expectation is the sampler's row; the benchmark exists
to measure that rather than assume it.

### Preview (`apple/preview`)

`moon run dev.mbtx preview [example]` builds and opens one window for authoring a
scene; it then polls the mtimes of every `.mbt` (plus `moon.pkg`/`moon.mod`)
outside `_build` and `vendor`, and on a change rebuilds and relaunches. A failed
build leaves the running window alone. The new process restores example, time,
speed, play state, input values and window position from
`_build/preview-state.txt` (`--state`; the app rewrites it every 0.5 s and on
close).

- Transport: play/pause, restart, speed 0.25x/0.5x/1x, a scrubber over
  `Example.cycle` seconds. Reaching the end restarts at 0 keeping the input values.
  Scrubbing pauses and seeks: the native clock gets `speed = 0` and
  `timeOffset = origin + t` (`Stage::seek`), the sampler draws `frame(t)`.
  Playing uses `Stage::play(from: t)` and sets the layer speed to the chosen one.
- Inputs: `controls(scene)` maps each input to a widget: `BoolIn` to a checkbox,
  `NumberIn` to a slider over its range, `TriggerIn` to a button, `ChoiceIn` to
  a segmented control. A change is an `Act` event at the current time. Editing
  an earlier time drops the events after it (a branch), so scrubbing back shows
  history. Pointer events over the stage reach the scene as in the demo.
- Readout: the active state of every layer and every input value at `t`.
- Picker: the library examples plus `inputs`, a preview-only scene with a number,
  choice, bool and trigger.
- Headless: `preview [example] --snapshot out.png [--at T] [--set name=value ...]`
  draws the whole window (controls included) into a PNG without showing it. It
  uses the sampler only; `--set` inputs apply at time 0 (a trigger is fired at 0).
  `--state file` and `--seconds N` serve the relaunch loop.
- Pure and tested: `controls`, `Control::action`, `parse_action`, `Clock`,
  `Session` (event log, restart, restore) and `Saved` (the state file, `key=value`
  lines; inputs as `set.<name>=<value>`).

## Shader nodes

A `Shader` node is a box (`size`, positioned, transformed, masked, faded
like any node) whose pixels come from a fragment shader. `Shader { program,
uniforms }`: `program` is a build-time `ShaderProgram`, and each
`Uniform { name, init }` is the node property `Uniform(k)` (slot
`node * 64 + 32 + k`, at most 32), typed by `init` (`Num`, `Vec` or
`Color`), so uniforms tween, loop, take state targets, drives and
one-shots exactly like other properties. Core evaluates them:
`NodeFrame::uniforms` holds their values and `NodeFrame::clock` the node's
time (scene time less replicator delay); `NodeFrame::uniform_block()` is
the contract with the GPU: 32-bit float slots laid out by WGSL's uniform
address space rules for the struct `{ time: f32, size: vec2f, <uniforms> }`
(`f32` aligned to 4 bytes, `vec2f` to 8, `vec4f` to 16, zero padding
between, the block rounded up to 16 bytes). So the header is `(time, 0,
width, height)`, then `Num` `x`, `Vec` `(x, y)`, `Color` straight
`(r, g, b, a)` at their alignment. Shader nodes hit-test as their box.

Why build time: Core Animation already composites with Metal, so on Apple
a shader needs nothing but a Metal pipeline. The previous backend went
through wgpu (opraying/mbt-webgpu over a patched wgpu-native static library,
13.6 MB, built from source with cargo and cached in CI), which translated
WGSL to MSL with naga at run time and then drove Metal anyway. Now naga runs
once, at build time, and the app only compiles the MSL it embeds. Shaders
stay authored in WGSL, so they remain portable: an Android or web stage can
feed the same `.wgsl` (the composed module is embedded too, as
`ShaderProgram::wgsl`) to wgpu or the browser's WebGPU, binding the same
uniform block bytes at `@group(0) @binding(0)`.

Authoring a shader: put `<name>.wgsl` in a `shaders/` directory directly
inside a MoonBit package (a directory with `moon.pkg` that imports
`opraying/motion/core`), and run `moon run dev.mbtx shaders`. The file
declares the uniform struct and `shade`:

```wgsl
// #include _noise.wgsl         (optional: splices shaders/_noise.wgsl)
struct Uniforms {
  time: f32,                     // required header: node clock (s)
  size: vec2f,                   // required header: box size (points)
  color: vec4f,                  // then f32, vec2f or vec4f fields
  speed: f32,
}

fn shade(uv: vec2f, u: Uniforms) -> vec4f {
  // uv: unit box point, y down; return straight sRGB RGBA
  return vec4f(u.color.rgb, u.color.a * fract(u.time * u.speed));
}
```

`shaders` composes each file (partials `_*.wgsl` named by `// #include`
lines, then an epilogue: the binding `var<uniform> motion_uniforms:
Uniforms` and a full-box quad, vertex `motion_vertex` drawn as a 4-vertex
triangle strip, fragment `motion_fragment` premultiplying `shade`'s
clamped colour), translates it with naga-cli (pinned `31.0.1`; installed
into `_tools/bin` with `cargo install --locked` when missing), which
validates it first, and writes the package's `shaders_generated.mbt`: per
shader the composed WGSL, the MSL and `pub let <name>_shader :
@MotionCore.ShaderProgram` (`name`, `fields`, `wgsl`, `msl`, `vertex`,
`fragment`). Commit it. A WGSL error, a missing `shade`, a header other
than `time: f32, size: vec2f` or a field of another type (`vec3f` has a
different alignment and is not supported) fails the command. naga-cli takes
no MSL binding map and writes the uniform argument as `[[user(fake0)]]`;
the generator rewrites it to `[[buffer(0)]]`. naga keeps WGSL's layout in
MSL by emitting explicit padding (`float time; char _pad1[4]; float2
size; ...`), and the `apple/ca` test "the GPU reads every uniform where
uniform_block puts it" renders `apple/ca/shaders/uniform_probe.wgsl` (f32,
vec2f and vec4f fields crossing every padding case) and reads every slot
back from the pixels. `moon run dev.mbtx check` runs `shaders --check`: with
the pinned naga it regenerates in memory and fails on any difference;
without it, it compares the `// wgsl <file> fnv1a64 <hash>` stamp lines of
each generated file with hashes of the composed WGSL.

`s.shader(size=, at=, program=, uniforms=[...])` returns a `ShaderNode`
(`node` plus `num(name)`, `vec(name)`, `color(name)` typed `Prop`s; a
wrong name or type aborts). `program` is typed, so an inline WGSL or MSL
string is a compile error. Uniforms are given by name with `@Motion.float`
(`f32`), `float2` (`vec2f`), `rgba` (`vec4f`), in any order; they are
put in the program's field order, a field not given starts at zero, and a
name the program does not declare, a wrong type or a duplicate aborts.
Built-in effects (WGSL in `motion/shaders/`) return an `Effect { program,
uniforms }`: `noise_glow`, `frost` (frosted glass; a shader cannot see
what is behind it, so the blur is suggested by frost texture, not sampled),
`ripple`, `gradient_mesh`, `film_grain`; their programs are also public as
`@Motion.<name>_shader`. Replicator tints are not applied to shader output.

macOS backend (`apple/ca/shader.mbt`): Metal through opraying/objc2. One
device and queue serve every node; pipelines are compiled from the program's
MSL (`newLibraryWithSource`, entry points `vertex`/`fragment`) once per
program and pixel format, and a compile failure is reported, not fatal. A
shader node's layer is a plain `CALayer` (so native position, transform,
opacity, mask and clip apply) with a `CAMetalLayer` sublayer
(`bgra8Unorm`, premultiplied). `Stage::show` packs the frame's uniform
block (`setFragmentBytes` at index 0), draws the strip into the next
drawable and presents it. Shader nodes are always sampled: `lower.plan`
lists animated uniforms as `shader uniform (GPU, set per tick)`. With
`Stage::new(..., offscreen=true)` (used by `--snapshot` and film) the
shader renders into an `rgba8Unorm` texture read back (`getBytes`) into
the layer's contents, because `renderInContext` does not draw Metal
layers. `verify` compares the block actually handed to the GPU (decoded
from its bytes) with `uniform_block()` (relative error, tolerance 1e-6) and
the Metal layer's presentation bounds with the node size; it flags shaders
that failed to compile or were not drawn. Pixels are not verified against
the core (GPU output has no core reference). Moving from wgpu to direct
Metal left the voice-orb and glass-card recordings byte-identical: wgpu's
Metal backend ran naga's MSL for the same WGSL.

## MotionView (`widget`, `hosts/ui-native/motionview`)

A ui-native view that plays a scene. The scene is rendered by the sampler
(`Stage::show` each tick), not by native animations: rate, pause, seek and
the loop override must stay exact, and native tracks cannot follow them.

```moonbit
let ctl = @MotionWidget.Controller::new(scene)
ctl.on_state_change((layer, from, to) => ...)  // a machine layer changed state
ctl.on_complete(() => ...)                     // the timeline reached its end
ctl.send(sw.on.set(true))                      // typed action, or set_bool(name, v),
ctl.fire("pop")                                // set_number, set_choice, toggle, fire
ctl.seek(1.5); ctl.pause(); ctl.play(); ctl.restart()

// in a view
@MotionUiNative.motion_view(ctl, bools=[("switch.on", m.enabled)], fires=[("pop", m.saves)],
  props=@MotionWidget.Props::new(fit=Cover, alignment=TopLeft, loop_=Once, rate=1.5),
  radius=10.0, width=56.0, height=34.0)
```

- **Props** (`@MotionWidget.Props`): `fit` (`Contain`, `Cover`, `Fill`, `Natural` = none),
  `alignment` (nine positions), `autoplay`, `loop_`, `paused`, `rate`,
  `essential`, `rest_at`. Props and bindings are ui-native custom props, which
  carry only strings, numbers and flags, so the view names its controller by id
  (a registry fills when `motion_view` runs).
- **Bindings**: `bools`/`numbers`/`choices` set an input when it differs;
  `fires` fires a trigger when its counter grows; `restart` restarts the timeline
  when its counter grows. First values are baselines (nothing fires on mount).
- **Fit**: `placement` maps scene space to view space (`Contain`/`Cover` keep
  the aspect, `Fill` stretches, `Natural` keeps the size; free space is split
  by the alignment). The view clips to its bounds (and `radius`). Without
  `width`/`height` the view is the scene's size.
- **Clock**: scene seconds, advanced by the 60 Hz `MotionHost` tick times `rate`
  while the controller runs (not paused by app code or prop, visible, rate > 0).
  Inputs are events stamped with the clock. `seek(t)` rewinds the clock and drops
  input events after `t`. A scene at rest is not redrawn.
- **Autoplay**: with `autoplay: false` the autoplay timeline waits at its first
  pose until `play`/`restart` (the machine runs regardless). `restart` plays the
  timeline from now.
- **Loop override** (`loop_`): `Authored` as written; `Once` one pass (the first
  pass of loops that repeat forever), holding the last pose; `Forever` repeats
  one pass. Implemented by prepending one repeat level to every autoplay track
  (`effective_scene`), so frames keep the same layout. Approximation: a property
  animated by several tracks picks its track by raw clock time, so under
  `Forever` it stays on the last track after the first pass.
- **Completion**: `on_complete` fires once when a timeline that ends (`Once`, or
  authored without forever loops) reaches its end; `restart` re-arms it.
  `on_state_change(layer, from, to)` fires when a layer's active state changes.
- **Visibility**: the controller's clock stops while the view has no window, a
  hidden ancestor, an empty size, or its window is minimised or occluded
  (`NSWindow.occlusionState`), and resumes where it stopped.
  `MotionHost::override_visibility` is for windows never ordered in.
- **Reduce Motion** (`NSWorkspace.accessibilityDisplayShouldReduceMotion`, polled
  each tick; `override_reduce_motion` for tests), unless the view is
  `essential`:
  1. the autoplay timeline shows its rest pose from the moment it starts: its
     end, or `rest_at` (a pose that reads well, such as the drawn checkmark, when
     the end is a fade-out); loops that repeat forever are skipped (one pass);
  2. an input shows its result at once: after each action the clock jumps by the
     scene's settle time (longest transition blend, number smoothing, one-shot),
     so springs, blends and trigger one-shots are over;
  3. `on_complete` fires at the jump for a timeline that has an end;
  4. essential motion (a progress spinner) plays as authored.
  A change of the setting while views are live applies at the next tick.

### Hosting in ui-native (v0.7.1)

ui-native already has the escape hatch: `@UiNative.custom_view(name, props~)`
builds `NativeKind::Custom(name)`, and `AppKitSurface::define_view` registers a
`CustomViewSpec` (`create`, `set_prop`, `measure_leaf`, `destroy`). No fork is
needed. The AppKit backend gives a custom node a flipped `NSView`
(`surface.view_of(id)`); `MotionHost` adds the `Stage` container to its layer
and places it with `placement` from the view's bounds each tick (inside a flipped
backing layer the container's own flip is turned off, or it would be mirrored).
Rough edges, with proposed upstream changes:

1. `AppKitSurface` has no `register_view` (UIKit has), so a spec's `create` calls
   `host_ops().create_node(Custom(name))` itself. Propose `register_view` on AppKit.
2. `mount_window` creates the surface and mounts before the app can call
   `define_view`. We mount with `AppKitSurface::new` + `mount_root` and relayout on
   resize ourselves. Propose a `setup : (AppKitSurface) -> Unit` hook on `mount_window`.
3. `CustomViewSpec` has no frame callback, so bounds are read each tick. Propose
   `set_frame : (Node, x, y, w, h) -> Unit` on the spec.
4. Custom nodes get no pointer events: scene listeners (Click on the switch) are
   not wired; the app drives inputs from its own state.

`dev.mbtx ui-snapshot --snapshot out.png [--toggle] [--save] [--at T] [--reduce-motion]`
mounts the settings demo on a window that is never ordered in and renders its
content view (`capture_window_png`). The host is stepped by hand, so the output
is deterministic and nothing is shown or activated.

## Designer gallery (`examples`)

Production-style scenes, each a reusable component function taking the
`Builder` and an `at` point, registered in `examples.mbt` with a scripted
event trace and tested (values at key times, interruption continuity) in
`showcase_test.mbt` and `gallery_test.mbt`. Shared palette and helpers live
in `palette.mbt`. The README gallery shows the first six; the others stay as
regression scenes.

Each showcase scene has one event, one hero object, and no motion without a
cause; text is limited to the product's own labels (a temperature, a timer,
a button label).

| Example | Shows |
| --- | --- |
| `pin-drop` (`pin_drop`) | an imported SVG street map; a `place` choice sends the pin on a spring from any state; a hop layer lifts, carries, drops and squashes it and fires a replicated ground ripple; re-picking mid-flight keeps position and velocity |
| `weather` (`weather_glyph`) | one path morphs sun → cloud (the disc is built with one arc per cloud segment so the morph has a good correspondence); replicated rays retract one after another; rain is a looping replicator; colour runs on a faster layer than shape; the temperature rolls while faded out |
| `hold-to-delete` (`hold_delete`) | a fill tracks the press linearly; letting go early drains it on a spring that starts at the fill's speed; holding through (exit time) morphs the trash glyph into a check; a white copy of the content rides inside the fill's clip, moving against it, so text inverts where the fill covers it |
| `record-button` (`record_button`) | disc → stop square (size and radius springs); a 24-bar replicator reads one looping sample clip at increasing delays, so the waveform fills in from the right and scrolls; a glyph-layer timer ticks; all of it keeps playing through a main-thread stall |
| `like-button` | press squash, pop with overshoot, outline-to-plump path morph, ring plus two replicated bursts, odometer count roll; unlike deflates and rolls back |
| `loader-to-result` | trim start/end chase on a rotating loop; a choice input `result` morphs one two-contour path ring to a check or a cross, with shake and ripple |
| `tab-bar` | `tab` choice; two pills on different springs stretch towards the target; the active icon scales, tints and rises; labels crossfade |
| `progress-ring` | `progress` number with spring smoothing drives a gradient ring (gradient rect masked by the arc trim) and the percentage; completion pulse and check draw |

download-button, notification-stack, confetti and skeleton-shimmer were removed
after a taste audit: each was a generic pattern (stock SaaS cards, rainbow
particles, placeholder bars) whose techniques the scenes above cover.

Patterns worth knowing:

- A trigger is true for the whole pass, so a chain of transitions that all
  consume it fires in one pass. Give such transitions a short dwell (`after`)
  or use a different trigger (weather: `after=0.05` on each step of its cycle).
- A state that plays a timeline with explicit `from` values should be entered
  by a cut transition (`dur=0`); otherwise the blend offset cancels the start.
- A replicator evaluates instance `i` at `t - i * delay`, including state
  machine state, so cut transitions leave late instances finishing, and a
  one-shot releases at its clip end: pad the clip by `count * delay`.
- A tween without `from` inside a state's `play` starts from the node's
  initial value, not from the value the state's `set` gives it; give it a
  `from` (hold-to-delete's drain) or start the clip with a `jump` (the
  weather temperature).
- A choice input whose initial case is a target of `from_any` enters that
  state on load; add a neutral first case (pin-drop's `start`) when entering
  should only happen on a pick.
- A looping `seq`'s first tween starts each pass from `Start` unless it has
  a `from`; give it the last key's value so passes join (record-button).
- A clear fill is not hittable; hit regions use `hit_fill` (alpha 0.002).
- A gradient ring is a gradient rect masked by the arc path (there are no
  gradient strokes). These were written when gradients, springs, replicators and
  machine states were all sampled; they now lower natively and `verify` covers them.
