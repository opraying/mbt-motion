///|
/// Largest absolute difference between presentation-layer values and the
/// core evaluator, per kind of value.
pub struct Errors {
  worst : Map[String, Double]
  where_ : Map[String, String]
  mut flags : Int32
  details : Array[String]
}

///|
pub fn Errors::new() -> Errors {
  { worst: Map([]), where_: Map([]), flags: 0, details: [], }
}

///|
fn Errors::note(
  self : Errors,
  kind : String,
  at : String,
  got : Array[Double],
  want : Array[Double],
) -> Unit {
  let mut err = if got.length() == want.length() { 0.0 } else { 1.0 / 0.0 }
  if got.length() != want.length() && self.details.length() < 10 {
    self.details.push(
      "\{kind} \{at}: \{got.length()} values, want \{want.length()}",
    )
  }
  for
    i in 0..<(if got.length() < want.length() {
      got.length()
    } else {
      want.length()
    }) {
    let d = (got[i] - want[i]).abs()
    if d > err || d.is_nan() {
      err = d
    }
  }
  if err > self.worst.get(kind).unwrap_or(-1.0) {
    self.worst[kind] = err
    self.where_[kind] = at
  }
}

///|
fn Errors::flag(self : Errors, at : String, ok : Bool) -> Unit {
  if !ok {
    self.flags += 1
    if self.details.length() < 10 {
      self.details.push(at)
    }
  }
}

///|
fn rgba(c : (Double, Double, Double, Double)) -> Array[Double] {
  [c.0, c.1, c.2, c.3]
}

///|
/// Compares the presentation layers (what Core Animation renders now) with
/// `frame`, which must be the core frame at the stage's current time.
/// With `native_only`, only natively animated channels are compared.
pub fn Stage::measure(
  self : Stage,
  frame : @core.Frame,
  errors : Errors,
  native_only~ : Bool = false,
) -> Unit {
  for n in frame.nodes {
    guard self.handles.get(n.key) is Some(handle) else { continue }
    let at = "\{n.key} @ \{frame.time}"
    guard handle.layer().presentation_layer() is Some(p) else {
      errors.flag("\{at}: no presentation layer", false)
      continue
    }
    let shape = () => @QuartzCore.CAShapeLayer::from_object(p.as_object())
    let wanted = (c : @lower.Channel) => {
      (!native_only || self.is_animated(n.key, c)) &&
      !(n.replicated && c is (Position | Anchor | Rotation | ScaleX | ScaleY))
    }
    if n.replicated && !native_only {
      let got = p.transform()
      let m = n.matrix
      errors.note("transform", at, [got.m11, got.m12, got.m21, got.m22], [
        m.a,
        m.b,
        m.c,
        m.d,
      ])
      errors.note("position", at, [got.m41, got.m42], [m.e, m.f])
    }
    let mut width = 0.0
    for entry in @lower.expected(n) {
      let (channel, sample) = entry
      if channel is LineWidth && sample is Scalar(w) {
        width = w
      }
      if !wanted(channel) {
        continue
      }
      let is_shape = handle is Shape(_, _)
      match (channel, sample) {
        (Position, Point(x, y)) => {
          let got = p.position()
          errors.note("position", at, [got.x, got.y], [x, y])
        }
        (Anchor, Point(x, y)) => {
          let got = p.anchor_point()
          errors.note("transform", at, [got.x, got.y], [x, y])
        }
        (Opacity, Scalar(o)) => errors.note("opacity", at, [p.opacity()], [o])
        (Hidden, Flag(h)) => errors.flag("\{at}: hidden", p.is_hidden() == h)
        (Bounds, Point(w, h)) => {
          let size = p.bounds().size
          errors.note("size", at, [size.width, size.height], [w, h])
        }
        (ShadowOpacity, Scalar(x)) =>
          errors.note("opacity", at, [p.shadow_opacity()], [x])
        (ShadowRadius, Scalar(x)) =>
          errors.note("shadow", at, [p.shadow_radius()], [x])
        (ShadowOffset, Point(x, y)) => {
          let got = p.shadow_offset()
          errors.note("shadow", at, [got.width, got.height], [x, y])
        }
        (ShadowColor, Rgba(r, g, b, a)) =>
          errors.note("color", at, rgba(color_components(p.shadow_color())), [
            r, g, b, a,
          ])
        (Outline, Shape(g)) if is_shape => {
          let got = path_polyline(shape().path(), steps=96)
          let want = outline_path(g).with_raw(q => {
            path_polyline(q.as_cgpath(), steps=96)
          })
          let dist = shape_distance(got, want)
          errors.note("outline", at, [dist], [0.0])
        }
        (Fill, Rgba(r, g, b, a)) if n.fill is Solid(_) =>
          match handle {
            Shape(_, _) =>
              errors.note(
                "color",
                at,
                rgba(color_components(shape().fill_color())),
                [r, g, b, a],
              )
            Words(_) => {
              let got = color_components(
                @QuartzCore.CATextLayer::from_object(p.as_object()).foreground_color(),
              )
              errors.note("color", at, rgba(got), [r, g, b, a])
            }
            _ => ()
          }
        (LineWidth, Scalar(w)) if is_shape =>
          errors.note("lineWidth", at, [shape().line_width()], [w])
        (Stroke, Rgba(r, g, b, a)) if is_shape => {
          let color = shape().stroke_color()
          if @Objc2Runtime.ptr_is_null(color.as_ptr()) {
            errors.flag("\{at}: stroke dropped", width <= 0.0 || a == 0.0)
          } else {
            errors.note("color", at, rgba(color_components(color)), [r, g, b, a])
          }
        }
        (StrokeStart, Scalar(x)) if is_shape =>
          errors.note("trim", at, [shape().stroke_start()], [x])
        (StrokeEnd, Scalar(x)) if is_shape =>
          errors.note("trim", at, [shape().stroke_end()], [x])
        (DashPhase, Scalar(x)) if is_shape =>
          errors.note("lineWidth", at, [shape().line_dash_phase()], [x])
        (Words, Text(s)) => {
          let got = match
            @QuartzCore.CATextLayer::from_object(p.as_object()).string() {
            Some(obj) =>
              @Foundation.NSString::from_object(obj.as_object()).to_string()
            None => ""
          }
          errors.flag("\{at}: string \{got} != \{s}", got == s)
        }
        _ => ()
      }
    }
    if handle is Gpu(_, view) && !native_only {
      // Pixels cannot be checked; the uniform block the GPU got can.
      errors.flag("\{at}: shader not drawn", view.sent.length() > 0)
      if view.error is Some(e) {
        errors.flag("\{at}: shader \{e}", false)
      }
      let want = n.uniform_block()
      let unit = (x : Double) => if x.abs() > 1.0 { x.abs() } else { 1.0 }
      errors.note(
        "uniform",
        at,
        view.sent.mapi((i, x) => x / unit(want.get(i).unwrap_or(1.0))),
        want.map(x => x / unit(x)),
      )
      if view.metal is Some(m) {
        match m.as_calayer().presentation_layer() {
          Some(ml) => {
            let size = ml.bounds().size
            errors.note("size", at, [size.width, size.height], [
              n.size.0,
              n.size.1,
            ])
          }
          None => errors.flag("\{at}: no metal presentation layer", false)
        }
      }
    }
    if wanted(Rotation) || wanted(ScaleX) || wanted(ScaleY) {
      let m = p.transform()
      let r = n.rotation * @math.PI / 180.0
      let (cos, sin) = (@math.cos(r), @math.sin(r))
      let (sx, sy) = n.scale
      errors.note("transform", at, [m.m11, m.m12, m.m21, m.m22], [
        cos * sx,
        sin * sx,
        -sin * sy,
        cos * sy,
      ])
    }
  }
}

///|
/// Kinds of value `measure` reports, in report order.
pub let kinds : Array[String] = [
  "position", "transform", "opacity", "size", "outline", "color", "lineWidth", "trim",
  "shadow", "uniform",
]

///|
pub fn Errors::worst_of(self : Errors, kind : String) -> Double {
  self.worst.get(kind).unwrap_or(0.0)
}

///|
pub fn Errors::where_of(self : Errors, kind : String) -> String {
  self.where_.get(kind).unwrap_or("")
}
