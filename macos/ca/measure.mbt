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
pub fn Stage::measure(
  self : Stage,
  frame : @core.Frame,
  errors : Errors,
) -> Unit {
  for id in frame.order {
    guard self.handles.get(id) is Some(handle) else { continue }
    let at = "\{id} @ \{frame.time}"
    guard handle.layer().presentation_layer() is Some(p) else {
      errors.flag("\{at}: no presentation layer", false)
      continue
    }
    let node = self.scene.nodes[id]
    let mut rotation = 0.0
    let mut sx = 1.0
    let mut sy = 1.0
    let mut width = 0.0
    for entry in @lower.expected(self.scene, frame, id) {
      match (entry.0, entry.1) {
        (Position, Point(x, y)) => {
          let got = p.position()
          errors.note("position", at, [got.x, got.y], [x, y])
        }
        (Rotation, Scalar(r)) => rotation = r
        (ScaleX, Scalar(x)) => sx = x
        (ScaleY, Scalar(y)) => sy = y
        (Opacity, Scalar(o)) => errors.note("opacity", at, [p.opacity()], [o])
        (Hidden, Flag(h)) => errors.flag("\{at}: hidden", p.is_hidden() == h)
        (Bounds, Point(w, h)) => {
          let size = p.bounds().size
          errors.note("size", at, [size.width, size.height], [w, h])
        }
        (Outline, Shape(g)) =>
          if self.is_animated(id, Outline) {
            let got = path_polyline(
              @QuartzCore.CAShapeLayer::from_object(p.as_object()).path(),
            )
            let want = outline_path(g).with_raw(q => {
              path_polyline(q.as_cgpath())
            })
            errors.note("outline", at, [shape_distance(got, want)], [0.0])
          }
        (Fill, Rgba(r, g, b, a)) =>
          match (handle, node) {
            (Shape(_), Path(_, false)) => ()
            (Shape(_), _) => {
              let got = color_components(
                @QuartzCore.CAShapeLayer::from_object(p.as_object()).fill_color(),
              )
              errors.note("color", at, rgba(got), [r, g, b, a])
            }
            (Words(_), _) => {
              let got = color_components(
                @QuartzCore.CATextLayer::from_object(p.as_object()).foreground_color(),
              )
              errors.note("color", at, rgba(got), [r, g, b, a])
            }
            _ => ()
          }
        (LineWidth, Scalar(w)) => {
          width = w
          let got = @QuartzCore.CAShapeLayer::from_object(p.as_object()).line_width()
          errors.note("lineWidth", at, [got], [w])
        }
        (Stroke, Rgba(r, g, b, a)) => {
          let color = @QuartzCore.CAShapeLayer::from_object(p.as_object()).stroke_color()
          if @Objc2Runtime.ptr_is_null(color.as_ptr()) {
            errors.flag("\{at}: stroke dropped", width <= 0.0 || a == 0.0)
          } else {
            errors.note("color", at, rgba(color_components(color)), [r, g, b, a])
          }
        }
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
    let m = p.transform()
    let (cos, sin) = (@math.cos(rotation), @math.sin(rotation))
    errors.note("transform", at, [m.m11, m.m12, m.m21, m.m22], [
      cos * sx,
      sin * sx,
      -sin * sy,
      cos * sy,
    ])
  }
}

///|
/// Kinds of value `measure` reports, in report order.
pub let kinds : Array[String] = [
  "position", "transform", "opacity", "size", "outline", "color", "lineWidth",
]

///|
pub fn Errors::worst_of(self : Errors, kind : String) -> Double {
  self.worst.get(kind).unwrap_or(0.0)
}

///|
pub fn Errors::where_of(self : Errors, kind : String) -> String {
  self.where_.get(kind).unwrap_or("")
}
