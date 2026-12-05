///|
/// A Core Animation layer property.
#derive(Eq, Hash, Debug)
pub(all) enum Channel {
  Position
  Anchor
  Rotation
  ScaleX
  ScaleY
  Opacity
  Hidden
  Bounds
  Outline
  Fill
  Gradient
  Stroke
  LineWidth
  StrokeStart
  StrokeEnd
  Dashes
  DashPhase
  ShadowColor
  ShadowOpacity
  ShadowRadius
  ShadowOffset
  Words
}

///|
/// Key path of the channel on a layer of the given kind.
pub fn Channel::key_path(self : Channel, kind : @core.Kind) -> String {
  match self {
    Position => "position"
    Anchor => "anchorPoint"
    Rotation => "transform.rotation.z"
    ScaleX => "transform.scale.x"
    ScaleY => "transform.scale.y"
    Opacity => "opacity"
    Hidden => "hidden"
    Bounds => "bounds.size"
    Outline => "path"
    Fill => if kind is Text(_) { "foregroundColor" } else { "fillColor" }
    Gradient => "colors"
    Stroke => "strokeColor"
    LineWidth => "lineWidth"
    StrokeStart => "strokeStart"
    StrokeEnd => "strokeEnd"
    Dashes => "lineDashPattern"
    DashPhase => "lineDashPhase"
    ShadowColor => "shadowColor"
    ShadowOpacity => "shadowOpacity"
    ShadowRadius => "shadowRadius"
    ShadowOffset => "shadowOffset"
    Words => "string"
  }
}

///|
/// A shape layer's outline in its bounds `[0, w] x [0, h]`.
#derive(Eq, Debug)
pub(all) enum Geometry {
  RoundRect(Double, Double, Double)
  Oval(Double, Double)
  Curve(@core.Path)
}

///|
pub fn Geometry::path(self : Geometry) -> @core.Path {
  match self {
    RoundRect(w, h, r) => @core.Path::round_rect(w, h, r)
    Oval(w, h) => @core.Path::oval(w, h)
    Curve(p) => p
  }
}

///|
#derive(Eq, Debug)
pub(all) enum Sample {
  Scalar(Double)
  Point(Double, Double)
  Rgba(Double, Double, Double, Double)
  Flag(Bool)
  Text(String)
  Shape(Geometry)
  Paint(@core.Paint)
  List(Array[Double])
}

///|
/// One native animation: keyframes of one channel under nested levels.
#derive(Debug)
pub(all) struct Track {
  node : Int32
  channel : Channel
  levels : Array[Level]
  discrete : Bool
  times : Array[Double]
  values : Array[Sample]
  timings : Array[Timing]
}

///|
/// Native tracks for the autoplay timeline, and why the other animated
/// properties are left to the sampler.
pub(all) struct Plan {
  tracks : Array[Track]
  sampled : Array[String]
}

///|
priv enum Source {
  Fixed(@core.Value)
  Animated(Curve)
  Sampled(String)
}

///|
fn replicated(scene : @core.Scene) -> @set.Set[Int32] {
  let out = @set.Set([])
  fn mark(id : Int32) {
    out.insert(id)
    for c in scene.nodes[id].children {
      mark(c)
    }
  }

  for node in scene.nodes {
    if node.kind is Replicator(_) {
      for c in node.children {
        mark(c)
      }
    }
  }
  out
}

///|
fn source(
  scene : @core.Scene,
  dynamic : @set.Set[Int32],
  copies : @set.Set[Int32],
  node : Int32,
  prop : @core.Prop,
) -> Source {
  let base = scene.nodes[node].base_value(prop)
  let s = @core.slot(node, prop)
  guard scene.autoplay.index.get(s) is Some(ids) else {
    return if dynamic.contains(s) {
      Sampled("state machine")
    } else {
      Fixed(base)
    }
  }
  if dynamic.contains(s) {
    return Sampled("state machine")
  }
  if copies.contains(node) {
    return Sampled("replicated")
  }
  if ids.length() > 1 {
    return Sampled("animated in several loops")
  }
  let track = scene.autoplay.tracks[ids[0]]
  if prop is Fill &&
    track.keys.iter().any(k => !(k.value is (Start | Set(Paint(Solid(_)))))) {
    return Sampled("gradient")
  }
  if prop is Dashes {
    return Sampled("dash pattern")
  }
  let levels : Array[Level] = track.levels.map(r => {
    Level::Repeat(r.begin, r.period, r.count, r.reverse)
  })
  if levels.is_empty() {
    let last = track.keys[track.keys.length() - 1].at
    if last <= 0.0 {
      return Fixed(@core.sample_keys(prop, track.keys, 1.0, base))
    }
    levels.push(Span(0.0, last))
  }
  match keyframes(prop, track.keys, base, levels) {
    Some(curve) => Animated(curve)
    None =>
      Sampled(
        if track.keys.iter().any(k => k.ease is Spring(_)) {
          "spring"
        } else {
          "clipped cubic with no timing function"
        },
      )
  }
}

///|
fn track(
  node : Int32,
  channel : Channel,
  curve : Curve,
  f : (@core.Value) -> Sample,
) -> Track {
  {
    node,
    channel,
    levels: curve.levels,
    discrete: curve.discrete,
    times: curve.times,
    values: curve.values.map(f),
    timings: curve.timings,
  }
}

///|
fn same_timing(a : Curve, b : Curve) -> Bool {
  a.levels == b.levels && a.times == b.times && a.timings == b.timings
}

///|
/// Curve parameters in (0, 1) where the timing curve's output equals `y`.
fn crossings(timing : Timing, y : Double) -> Array[Double] {
  match timing {
    Linear => if y > 0.0 && y < 1.0 { [y] } else { [] }
    Cubic(_, y1, _, y2) => {
      let f = (s : Double) => @core.bezier(y1, y2, s) - y
      let out = []
      let steps = 256
      for k in 0..<steps {
        let mut a = k.to_double() / steps.to_double()
        let mut b = (k + 1).to_double() / steps.to_double()
        let fa = f(a)
        if (fa < 0.0) == (f(b) < 0.0) {
          continue
        }
        for _ in 0..<60 {
          let m = (a + b) / 2.0
          if (f(m) < 0.0) == (fa < 0.0) {
            a = m
          } else {
            b = m
          }
        }
        let s = (a + b) / 2.0
        if s > 1.0e-9 && s < 1.0 - 1.0e-9 {
          out.push(s)
        }
      }
      out
    }
  }
}

///|
/// A rect or ellipse outline, `(w, h, r)` per keyframe. The radius clamp
/// bends the outline where it starts or stops; each bend becomes a keyframe
/// so the outline is linear between keyframes and native path animation is
/// exact.
fn outline_track(
  id : Int32,
  rect : Bool,
  levels : Array[Level],
  times : Array[Double],
  params : Array[(Double, Double, Double)],
  timings : Array[Timing],
  problems : Array[String],
) -> Track {
  let lerp = (
    a : (Double, Double, Double),
    b : (Double, Double, Double),
    u : Double,
  ) => (a.0 + (b.0 - a.0) * u, a.1 + (b.1 - a.1) * u, a.2 + (b.2 - a.2) * u)
  let out_times = [times[0]]
  let out_params = [params[0]]
  let out_timings = []
  for i in 0..<timings.length() {
    let (p0, p1, t0, t1) = (params[i], params[i + 1], times[i], times[i + 1])
    let kinks = []
    if rect && p0 != p1 {
      let gs = [
        (p : (Double, Double, Double)) => p.2 - p.0 / 2.0,
        (p : (Double, Double, Double)) => p.2 - p.1 / 2.0,
        (p : (Double, Double, Double)) => p.0 - p.1,
        (p : (Double, Double, Double)) => p.2,
      ]
      for g in gs {
        let (g0, g1) = (g(p0), g(p1))
        if g0 != g1 {
          kinks.append(crossings(timings[i], g0 / (g0 - g1)))
        }
      }
    }
    kinks.sort()
    let cuts = [0.0]
    for s in kinks {
      if s - cuts[cuts.length() - 1] > 1.0e-9 {
        cuts.push(s)
      }
    }
    cuts.push(1.0)
    for j in 0..<(cuts.length() - 1) {
      let (s0, s1) = (cuts[j], cuts[j + 1])
      let (x, y, timing) = match timings[i] {
        Linear => (s1, s1, Some(Timing::Linear))
        Cubic(x1, y1, x2, y2) =>
          (
            @core.bezier(x1, x2, s1),
            @core.bezier(y1, y2, s1),
            if cuts.length() == 2 {
              Some(timings[i])
            } else {
              sub_curve(x1, y1, x2, y2, s0, s1)
            },
          )
      }
      out_times.push(t0 + (t1 - t0) * x)
      out_params.push(if s1 >= 1.0 { p1 } else { lerp(p0, p1, y) })
      match timing {
        Some(timing) => out_timings.push(timing)
        None => {
          problems.push(
            "node \{id}: outline bends inside a flat stretch of its easing",
          )
          out_timings.push(Linear)
        }
      }
    }
  }
  {
    node: id,
    channel: Outline,
    levels,
    discrete: false,
    times: out_times,
    values: out_params.map(p => {
      let (w, h, r) = p
      Shape(
        if rect {
          RoundRect(w, h, @core.clamp_radius(w, h, r))
        } else {
          Oval(w, h)
        },
      )
    }),
    timings: out_timings,
  }
}

///|
/// Largest change one keyframe segment may make, per channel. Core Animation
/// snaps a segment to its end value when its local progress is within about
/// 1e-3 of an end (measured on macOS), so a segment that moves `d` can be
/// off by ~1e-3 * d next to a keyframe. Splitting bounds that error.
fn step_of(channel : Channel) -> Double {
  match channel {
    Position | Bounds | Outline | ShadowOffset => 2.0
    LineWidth | ShadowRadius | DashPhase => 0.2
    Anchor | Rotation | ScaleX | ScaleY | Opacity | Fill | Stroke => 0.02
    StrokeStart | StrokeEnd | ShadowOpacity | ShadowColor => 0.02
    Hidden | Words | Gradient | Dashes => 1.0 / 0.0
  }
}

///|
fn spread(a : Sample, b : Sample) -> Double {
  let d = (x : Double, y : Double) => (x - y).abs()
  let most = (xs : Array[Double]) => {
    xs.fold(init=0.0, (m, x) => if x > m { x } else { m })
  }
  match (a, b) {
    (Scalar(x), Scalar(y)) => d(x, y)
    (Point(x0, y0), Point(x1, y1)) => most([d(x0, x1), d(y0, y1)])
    (Rgba(r0, g0, b0, a0), Rgba(r1, g1, b1, a1)) =>
      most([d(r0, r1), d(g0, g1), d(b0, b1), d(a0, a1)])
    (Shape(RoundRect(w0, h0, r0)), Shape(RoundRect(w1, h1, r1))) =>
      most([d(w0, w1), d(h0, h1), d(r0, r1)])
    (Shape(Oval(w0, h0)), Shape(Oval(w1, h1))) => most([d(w0, w1), d(h0, h1)])
    (Shape(Curve(p)), Shape(Curve(q))) =>
      match
        (@core.Value::Path(p).components(), @core.Value::Path(q).components()) {
        (Some(x), Some(y)) if x.length() == y.length() =>
          most(Array::makei(x.length(), i => d(x[i], y[i])))
        _ => 0.0
      }
    _ => 0.0
  }
}

///|
/// `a + (b - a) * u` per component; outlines interpolate their parameters
/// (or points), as Core Animation does.
pub fn Sample::lerp(a : Sample, b : Sample, u : Double) -> Sample {
  let l = (x : Double, y : Double) => x + (y - x) * u
  match (a, b) {
    (Scalar(x), Scalar(y)) => Scalar(l(x, y))
    (Point(x0, y0), Point(x1, y1)) => Point(l(x0, x1), l(y0, y1))
    (Rgba(r0, g0, b0, a0), Rgba(r1, g1, b1, a1)) =>
      Rgba(l(r0, r1), l(g0, g1), l(b0, b1), l(a0, a1))
    (Shape(RoundRect(w0, h0, r0)), Shape(RoundRect(w1, h1, r1))) =>
      Shape(RoundRect(l(w0, w1), l(h0, h1), l(r0, r1)))
    (Shape(Oval(w0, h0)), Shape(Oval(w1, h1))) =>
      Shape(Oval(l(w0, w1), l(h0, h1)))
    (Shape(Curve(p)), Shape(Curve(q))) =>
      Shape(Curve(@core.mix(Path(p), Path(q), u).path()))
    _ => if u < 1.0 { a } else { b }
  }
}

///|
/// Steepest slope of a timing curve (1 for linear), capped.
fn steepest(timing : Timing) -> Double {
  match timing {
    Linear => 1.0
    Cubic(x1, y1, x2, y2) => {
      let mut worst = 1.0
      let n = 64
      for k in 0..<n {
        let s0 = k.to_double() / n.to_double()
        let s1 = (k + 1).to_double() / n.to_double()
        let dx = @core.bezier(x1, x2, s1) - @core.bezier(x1, x2, s0)
        let dy = (@core.bezier(y1, y2, s1) - @core.bezier(y1, y2, s0)).abs()
        let slope = if dx > 1.0e-9 { dy / dx } else { 50.0 }
        if slope > worst {
          worst = slope
        }
      }
      if worst > 50.0 {
        50.0
      } else {
        worst
      }
    }
  }
}

///|
/// Splits continuous segments into exact sub-segments (linear pieces, or
/// sub-curves of the cubic) so no piece moves more than the channel's step.
pub fn subdivide(track : Track) -> Track {
  if track.discrete {
    return track
  }
  let step = step_of(track.channel)
  let times = [track.times[0]]
  let values = [track.values[0]]
  let timings = []
  for i, timing in track.timings {
    let (t0, t1) = (track.times[i], track.times[i + 1])
    let (v0, v1) = (track.values[i], track.values[i + 1])
    let raw = (spread(v0, v1) * steepest(timing) / step).ceil()
    let n = if t1 <= t0 || raw <= 1.0 {
      1
    } else if raw > 256.0 {
      256
    } else {
      raw.to_int()
    }
    for k in 1..<=n {
      let s0 = (k - 1).to_double() / n.to_double()
      let s1 = k.to_double() / n.to_double()
      let (x, y, piece) = match timing {
        Linear => (s1, s1, Timing::Linear)
        Cubic(a, b, c, d) =>
          if n == 1 {
            (1.0, 1.0, timing)
          } else {
            (
              @core.bezier(a, c, s1),
              @core.bezier(b, d, s1),
              sub_curve(a, b, c, d, s0, s1).unwrap_or(Linear),
            )
          }
      }
      times.push(if k == n { t1 } else { t0 + (t1 - t0) * x })
      values.push(if k == n { v1 } else { v0.lerp(v1, y) })
      timings.push(piece)
    }
  }
  { ..track, times, values, timings, }
}

///|
fn color_sample(c : @core.Color) -> Sample {
  Rgba(c.r, c.g, c.b, c.a)
}

///|
/// Lowers the autoplay timeline. Properties that cannot be lowered exactly,
/// or that the state machine, drives or one-shots also write, are listed in
/// `sampled` and left to the sampler.
pub fn plan(scene : @core.Scene) -> Plan {
  let plan = { tracks: [], sampled: [], }
  let dynamic = scene.dynamic_slots()
  let copies = replicated(scene)
  for id, node in scene.nodes {
    let at = (p : @core.Prop) => source(scene, dynamic, copies, id, p)
    let note = (p : @core.Prop, s : Source) => {
      if s is Sampled(why) {
        plan.sampled.push("\{node.name}.\{p.name()}: \{why}")
      }
    }
    let add = (channel : Channel, s : Source, f : (@core.Value) -> Sample) => {
      if s is Animated(curve) {
        plan.tracks.push(track(id, channel, curve, f))
      }
    }
    let each = (p : @core.Prop, channel : Channel, f : (@core.Value) -> Sample) => {
      let s = at(p)
      note(p, s)
      add(channel, s, f)
    }
    let scalar = (v : @core.Value) => Sample::Scalar(v.num())
    let point = (v : @core.Value) => {
      let (x, y) = v.vec()
      Sample::Point(x, y)
    }
    each(Position, Position, point)
    each(Anchor, Anchor, point)
    each(Opacity, Opacity, scalar)
    each(Visible, Hidden, v => Flag(!v.flag()))
    let pose = [at(Rotation), at(ScaleX), at(ScaleY)]
    if pose.iter().any(s => s is Sampled(_)) {
      for p in [@core.Prop::Rotation, ScaleX, ScaleY] {
        note(
          p,
          if at(p) is Sampled(_) {
            at(p)
          } else {
            Sampled("transform sampled")
          },
        )
      }
    } else {
      add(Rotation, pose[0], v => Scalar(v.num() * @math.PI / 180.0))
      add(ScaleX, pose[1], scalar)
      add(ScaleY, pose[2], scalar)
    }
    each(ShadowColor, ShadowColor, v => color_sample(v.color()))
    each(ShadowOpacity, ShadowOpacity, scalar)
    each(ShadowRadius, ShadowRadius, scalar)
    each(ShadowOffset, ShadowOffset, point)
    let size = at(Size)
    let radius = at(CornerRadius)
    match node.kind {
      Rect | Ellipse => {
        let rect = node.kind is Rect
        let sampled = size is Sampled(_) || (rect && radius is Sampled(_))
        if sampled {
          note(
            Size,
            if size is Sampled(_) {
              size
            } else {
              Sampled("outline sampled")
            },
          )
          if rect {
            note(
              CornerRadius,
              if radius is Sampled(_) {
                radius
              } else {
                Sampled("outline sampled")
              },
            )
          }
        } else {
          add(Bounds, size, point)
          let fixed_r = match radius {
            Fixed(v) => v.num()
            _ => 0.0
          }
          let push = (c : Curve, params : Array[(Double, Double, Double)]) => {
            plan.tracks.push(
              outline_track(
                id,
                rect,
                c.levels,
                c.times,
                params,
                c.timings,
                plan.sampled,
              ),
            )
          }
          match (size, radius) {
            (Animated(c), Fixed(_)) | (Animated(c), _) if !rect =>
              push(c, c.values.map(v => (v.vec().0, v.vec().1, fixed_r)))
            (Fixed(s), Animated(c)) if rect => {
              let (w, h) = s.vec()
              push(c, c.values.map(v => (w, h, v.num())))
            }
            (Animated(sc), Animated(rc)) if rect =>
              if same_timing(sc, rc) {
                push(
                  sc,
                  sc.values.mapi((i, v) => {
                    (v.vec().0, v.vec().1, rc.values[i].num())
                  }),
                )
              } else {
                plan.sampled.push(
                  "\{node.name}.size: size and radius animate on different keyframes",
                )
              }
            _ => ()
          }
        }
      }
      _ => {
        note(Size, size)
        add(Bounds, size, point)
      }
    }
    match node.kind {
      Rect | Ellipse | Path => {
        each(Fill, Fill, v => color_sample(v.color()))
        each(Stroke, Stroke, v => color_sample(v.color()))
        each(StrokeWidth, LineWidth, scalar)
        each(TrimStart, StrokeStart, scalar)
        each(TrimEnd, StrokeEnd, scalar)
        each(DashPhase, DashPhase, scalar)
        note(Dashes, at(Dashes))
        if node.kind is Path {
          // Core Animation does not interpolate rotating control points
          // linearly (endpoints match, tangents drift ~0.1 pt).
          let morph = match at(Shape) {
            Animated(_) => Sampled("path morph")
            other => other
          }
          note(Shape, morph)
        }
      }
      Text(_) => {
        each(Fill, Fill, v => color_sample(v.color()))
        each(Content, Words, v => Text(v.text()))
      }
      Shader(shader) =>
        for k, u in shader.uniforms {
          if at(Uniform(k)) is (Animated(_) | Sampled(_)) {
            plan.sampled.push(
              "\{node.name}.\{u.name}: shader uniform (GPU, set per tick)",
            )
          }
        }
      _ => ()
    }
  }
  { tracks: plan.tracks.map(subdivide), sampled: plan.sampled, }
}

///|
/// Every channel of a frame node as Core Animation should show it. Used by
/// the sampler and by verification. Colours include the replicator tint.
pub fn expected(n : @core.NodeFrame) -> Array[(Channel, Sample)] {
  let tint = (c : @core.Color) => {
    Sample::Rgba(c.r * n.tint.r, c.g * n.tint.g, c.b * n.tint.b, c.a * n.tint.a)
  }
  let out : Array[(Channel, Sample)] = [
    (Position, Point(n.position.0, n.position.1)),
    (Anchor, Point(n.anchor.0, n.anchor.1)),
    (Rotation, Scalar(n.rotation * @math.PI / 180.0)),
    (ScaleX, Scalar(n.scale.0)),
    (ScaleY, Scalar(n.scale.1)),
    (Opacity, Scalar(n.opacity)),
    (Hidden, Flag(!n.shown)),
    (Bounds, Point(n.size.0, n.size.1)),
    (ShadowColor, tint(n.shadow.color)),
    (ShadowOpacity, Scalar(n.shadow.opacity)),
    (ShadowRadius, Scalar(n.shadow.radius)),
    (ShadowOffset, Point(n.shadow.offset.0, n.shadow.offset.1)),
  ]
  let (w, h) = n.size
  let fill = match n.fill {
    Solid(c) => tint(c)
    _ => tint(@core.clear)
  }
  match n.kind {
    Rect | Ellipse | Path => {
      let geometry : Geometry = match n.kind {
        Rect => RoundRect(w, h, @core.clamp_radius(w, h, n.radius))
        Ellipse => Oval(w, h)
        _ => Curve(n.path)
      }
      out.push((Outline, Shape(geometry)))
      out.push((Fill, fill))
      out.push((Gradient, Paint(n.fill)))
      out.push((LineWidth, Scalar(n.stroke_width)))
      out.push((Stroke, tint(n.stroke)))
      out.push((StrokeStart, Scalar(n.trim.0)))
      out.push((StrokeEnd, Scalar(n.trim.1)))
      out.push((Dashes, List(n.dashes)))
      out.push((DashPhase, Scalar(n.dash_phase)))
    }
    Text(_) => {
      out.push((Fill, fill))
      out.push((Words, Text(n.content)))
    }
    _ => ()
  }
  out
}
