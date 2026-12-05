///|
/// A Core Animation layer property driven by one or more IR properties.
#derive(Eq, Hash, Debug)
pub(all) enum Channel {
  Position
  Rotation
  ScaleX
  ScaleY
  Opacity
  Bounds
  Outline
  Fill
  Stroke
  LineWidth
  Hidden
  Words
}

///|
/// Key path of the channel on a layer of the given node kind.
pub fn Channel::key_path(self : Channel, node : @core.Node) -> String {
  match self {
    Position => "position"
    Rotation => "transform.rotation.z"
    ScaleX => "transform.scale.x"
    ScaleY => "transform.scale.y"
    Opacity => "opacity"
    Bounds => "bounds.size"
    Outline => "path"
    Fill => if node is Text(_, _, _) { "foregroundColor" } else { "fillColor" }
    Stroke => "strokeColor"
    LineWidth => "lineWidth"
    Hidden => "hidden"
    Words => "string"
  }
}

///|
/// The outline of a rect or ellipse in its layer's bounds `[0, w] x [0, h]`.
#derive(Eq, Debug)
pub(all) enum Geometry {
  RoundRect(Double, Double, Double)
  Oval(Double, Double)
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
}

///|
/// One native animation: keyframes of one channel under a clock chain.
#derive(Debug)
pub(all) struct Track {
  node : String
  channel : Channel
  levels : Array[Level]
  discrete : Bool
  times : Array[Double]
  values : Array[Sample]
  timings : Array[Timing]
}

///|
/// Everything a scene needs natively. `unsupported` lists what cannot be
/// lowered exactly; such a scene must be driven by the sampler instead.
pub(all) struct Plan {
  tracks : Array[Track]
  unsupported : Array[String]
  notes : Array[String]
}

///|
priv enum Source {
  Fixed(@core.Value)
  Animated(Curve)
}

///|
fn source(
  scene : @core.Scene,
  node : String,
  property : @core.Property,
  problems : Array[String],
) -> Source {
  let fixed = () => Fixed(@core.value(scene, node, property, 0.0))
  let binding = match scene.binding(node, property) {
    Some(b) => @core.resolve(scene, b)
    None => None
  }
  guard binding is Some(Keys(clock, keys)) else {
    if property is Size &&
      binding is None &&
      scene.nodes.get(node) is Some(Text(_, _, _)) {
      return derived_text_size(scene, node, problems)
    }
    return fixed()
  }
  guard chain(scene, clock) is Some(levels) else { return fixed() }
  if levels.is_empty() {
    let last = keys[keys.length() - 1].at
    if last <= 0.0 {
      return fixed()
    }
    levels.push(Span(0.0, last + 1.0))
  }
  match keyframes(property, keys, levels) {
    Some(curve) => Animated(curve)
    None => {
      problems.push(
        "\{node}.\{property.name()}: a clipped cubic segment has no timing function",
      )
      fixed()
    }
  }
}

///|
fn derived_text_size(
  scene : @core.Scene,
  node : String,
  problems : Array[String],
) -> Source {
  guard scene.nodes.get(node) is Some(Text(_, font_size, _)) else {
    return Fixed(@core.value(scene, node, Size, 0.0))
  }
  match source(scene, node, Content, problems) {
    Fixed(_) => Fixed(@core.value(scene, node, Size, 0.0))
    Animated(curve) => {
      let values = curve.values.map(v => {
        guard v is Text(s) else { v }
        @core.Value::Vec(
          s.length().to_double() * font_size * 0.56,
          font_size * 1.25,
        )
      })
      Animated({ ..curve, values, })
    }
  }
}

///|
fn color_sample(v : @core.Value) -> Sample {
  let (r, g, b, a) = v.color()
  Rgba(r, g, b, a)
}

///|
/// Corner radius as a canvas `roundRect` draws it: never past half a side.
pub fn clamp_radius(w : Double, h : Double, r : Double) -> Double {
  let limit = (if w < h { w } else { h }) / 2.0
  if r > limit {
    limit
  } else if r < 0.0 {
    0.0
  } else {
    r
  }
}

///|
fn track(
  node : String,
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
/// A rect or ellipse outline, `(w, h, r)` per keyframe. Canvas clamps the
/// radius to half the shorter side, which bends the outline where the clamp
/// starts or stops. Each such point becomes a keyframe, so the outline stays
/// linear between keyframes and the native path animation is exact.
fn outline_track(
  id : String,
  node : @core.Node,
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
    if node is Rect && p0 != p1 {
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
            "\{id}: outline bends inside a flat stretch of its easing",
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
        if node is Rect {
          RoundRect(w, h, clamp_radius(w, h, r))
        } else {
          Oval(w, h)
        },
      )
    }),
    timings: out_timings,
  }
}

///|
fn outline(
  id : String,
  node : @core.Node,
  size : Source,
  radius : Source,
  plan : Plan,
) -> Unit {
  let push = (c : Curve, params : Array[(Double, Double, Double)]) => {
    plan.tracks.push(
      outline_track(
        id,
        node,
        c.levels,
        c.times,
        params,
        c.timings,
        plan.unsupported,
      ),
    )
  }
  let r_of = (s : Source) => {
    match s {
      Fixed(v) => v.num()
      Animated(_) => 0.0
    }
  }
  match (node, size, radius) {
    (Ellipse, Animated(c), _) | (Rect, Animated(c), Fixed(_)) =>
      push(
        c,
        c.values.map(v => {
          let (w, h) = v.vec()
          (w, h, r_of(radius))
        }),
      )
    (Rect, Fixed(s), Animated(c)) => {
      let (w, h) = s.vec()
      push(c, c.values.map(v => (w, h, v.num())))
    }
    (Rect, Animated(sc), Animated(rc)) =>
      if same_timing(sc, rc) {
        push(
          sc,
          sc.values.mapi((i, v) => {
            let (w, h) = v.vec()
            (w, h, rc.values[i].num())
          }),
        )
      } else {
        plan.unsupported.push(
          "\{id}: size and radius animate on different keyframes; the outline is not linear between them",
        )
      }
    _ => ()
  }
}

///|
/// Largest change one keyframe segment may make, per channel. Core Animation
/// snaps a segment to its end value when its local progress is within about
/// 1e-3 of an end (measured on macOS), so a segment that moves `d` can be
/// off by ~1e-3 * d next to a keyframe. Splitting bounds that error.
fn step_of(channel : Channel) -> Double {
  match channel {
    Position | Bounds | Outline => 2.0
    LineWidth => 0.2
    Rotation | ScaleX | ScaleY | Opacity | Fill | Stroke => 0.02
    Hidden | Words => 1.0 / 0.0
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
    _ => 0.0
  }
}

///|
/// `a + (b - a) * u` per component; outlines interpolate their parameters.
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
/// Lowers every keys binding of the scene to native tracks.
pub fn plan(scene : @core.Scene) -> Plan {
  let plan = { tracks: [], unsupported: [], notes: [], }
  for id, node in scene.nodes {
    let at = (p : @core.Property) => source(scene, id, p, plan.unsupported)
    let add = (channel : Channel, s : Source, f : (@core.Value) -> Sample) => {
      if s is Animated(curve) {
        plan.tracks.push(track(id, channel, curve, f))
      }
    }
    add(Position, at(Offset), v => {
      let (x, y) = v.vec()
      Point(x, y)
    })
    add(Rotation, at(Rotate), v => Scalar(v.num() * @math.PI / 180.0))
    let scale = at(Scale)
    add(ScaleX, scale, v => Scalar(v.vec().0))
    add(ScaleY, scale, v => Scalar(v.vec().1))
    add(Opacity, at(Opacity), v => Scalar(v.num()))
    add(Hidden, at(Visible), v => Flag(!v.flag()))
    match node {
      Group(_) => ()
      Rect | Ellipse | Path(_, _) => {
        if !(node is Path(_, _)) {
          let size = at(Size)
          add(Bounds, size, v => {
            let (w, h) = v.vec()
            Point(w, h)
          })
          outline(id, node, size, at(Radius), plan)
        }
        add(Fill, at(Fill), color_sample)
        add(Stroke, at(StrokeColor), color_sample)
        add(LineWidth, at(StrokeWidth), v => Scalar(v.num()))
      }
      Text(_, _, _) => {
        add(Fill, at(Fill), color_sample)
        add(Words, at(Content), v => Text(v.text()))
      }
      Image(src) => {
        add(Bounds, at(Size), v => {
          let (w, h) = v.vec()
          Point(w, h)
        })
        plan.notes.push("\{id}: image \{src} is not drawn (unsupported)")
      }
      Hole => ()
    }
  }
  let texts = scene.nodes.values().filter(n => n is Text(_, _, _)).count()
  if texts > 0 {
    plan.notes.push(
      "\{texts} text nodes use CATextLayer in a fixed wide box: glyph metrics differ from canvas and text size is not rendered",
    )
  }
  let tracks = plan.tracks.map(subdivide)
  { ..plan, tracks, }
}

///|
/// What every channel of node `id` should read at frame time `t`, straight
/// from the core evaluator. Used by the sampler and by verification.
pub fn expected(
  scene : @core.Scene,
  frame : @core.Frame,
  id : String,
) -> Array[(Channel, Sample)] {
  let state = frame.nodes[id]
  let node = scene.nodes[id]
  let rotate = @core.value(scene, id, Rotate, frame.time).num()
  let (sx, sy) = @core.value(scene, id, Scale, frame.time).vec()
  let visible = @core.value(scene, id, Visible, frame.time).flag()
  let out : Array[(Channel, Sample)] = [
    (Position, Point(state.matrix.e, state.matrix.f)),
    (Rotation, Scalar(rotate * @math.PI / 180.0)),
    (ScaleX, Scalar(sx)),
    (ScaleY, Scalar(sy)),
    (Opacity, Scalar(state.local_opacity)),
    (Hidden, Flag(!visible)),
  ]
  let (w, h) = state.size
  let (r, g, b, a) = state.fill
  let (sr, sg, sb, sa) = state.stroke_color
  match node {
    Rect | Ellipse | Path(_, _) => {
      if !(node is Path(_, _)) {
        out.push((Bounds, Point(w, h)))
        out.push(
          (
            Outline,
            Shape(
              if node is Rect {
                RoundRect(w, h, clamp_radius(w, h, state.radius))
              } else {
                Oval(w, h)
              },
            ),
          ),
        )
      }
      out.push((Fill, Rgba(r, g, b, a)))
      out.push((LineWidth, Scalar(state.stroke_width)))
      out.push((Stroke, Rgba(sr, sg, sb, sa)))
    }
    Text(_, _, _) => {
      out.push((Fill, Rgba(r, g, b, a)))
      out.push((Words, Text(state.content.unwrap_or(""))))
    }
    Image(_) | Hole => out.push((Bounds, Point(w, h)))
    Group(_) => ()
  }
  out
}
