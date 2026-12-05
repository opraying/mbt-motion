///|
#derive(Eq, Debug)
pub(all) enum Segment {
  Line(Double, Double)
  Cubic(Double, Double, Double, Double, Double, Double)
}

///|
#derive(Eq, Debug)
pub(all) struct Contour {
  mut start : (Double, Double)
  segments : Array[Segment]
  mut closed : Bool
}

///|
/// Cubic Bezier contours in the node's local space.
#derive(Eq, Debug)
pub(all) struct Path {
  contours : Array[Contour]
}

///|
pub fn Path::new() -> Path {
  { contours: [], }
}

///|
fn Path::current(self : Path) -> Contour {
  if self.contours.is_empty() {
    self.contours.push({ start: (0.0, 0.0), segments: [], closed: false, })
  }
  self.contours[self.contours.length() - 1]
}

///|
pub fn Path::move_to(self : Path, x : Double, y : Double) -> Path {
  self.contours.push({ start: (x, y), segments: [], closed: false, })
  self
}

///|
pub fn Path::line_to(self : Path, x : Double, y : Double) -> Path {
  self.current().segments.push(Line(x, y))
  self
}

///|
pub fn Path::cubic_to(
  self : Path,
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  x : Double,
  y : Double,
) -> Path {
  self.current().segments.push(Cubic(x1, y1, x2, y2, x, y))
  self
}

///|
/// Quadratic curve, stored as the equivalent cubic.
pub fn Path::quad_to(
  self : Path,
  qx : Double,
  qy : Double,
  x : Double,
  y : Double,
) -> Path {
  let (x0, y0) = self.current().end()
  self.cubic_to(
    x0 + 2.0 / 3.0 * (qx - x0),
    y0 + 2.0 / 3.0 * (qy - y0),
    x + 2.0 / 3.0 * (qx - x),
    y + 2.0 / 3.0 * (qy - y),
    x,
    y,
  )
}

///|
pub fn Path::close(self : Path) -> Path {
  self.current().closed = true
  self
}

///|
pub fn Path::polygon(
  points : Array[(Double, Double)],
  closed~ : Bool = true,
) -> Path {
  let p = Path::new()
  for i, pt in points {
    if i == 0 {
      ignore(p.move_to(pt.0, pt.1))
    } else {
      ignore(p.line_to(pt.0, pt.1))
    }
  }
  if closed && !points.is_empty() {
    ignore(p.close())
  }
  p
}

///|
let kappa : Double = 0.5522847498307936

///|
/// The outline of a rect with rounded corners in `[0, w] x [0, h]`: always
/// the same elements, so outlines of any size and radius interpolate.
pub fn Path::round_rect(w : Double, h : Double, r : Double) -> Path {
  let k = kappa * r
  Path::new()
  .move_to(r, 0.0)
  .line_to(w - r, 0.0)
  .cubic_to(w - r + k, 0.0, w, r - k, w, r)
  .line_to(w, h - r)
  .cubic_to(w, h - r + k, w - r + k, h, w - r, h)
  .line_to(r, h)
  .cubic_to(r - k, h, 0.0, h - r + k, 0.0, h - r)
  .line_to(0.0, r)
  .cubic_to(0.0, r - k, r - k, 0.0, r, 0.0)
  .close()
}

///|
/// The ellipse inscribed in `[0, w] x [0, h]`, starting at 3 o'clock.
pub fn Path::oval(w : Double, h : Double) -> Path {
  let (cx, cy, rx, ry) = (w / 2.0, h / 2.0, w / 2.0, h / 2.0)
  let (kx, ky) = (kappa * rx, kappa * ry)
  Path::new()
  .move_to(cx + rx, cy)
  .cubic_to(cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry)
  .cubic_to(cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy)
  .cubic_to(cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry)
  .cubic_to(cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy)
  .close()
}

///|
pub fn Segment::end(self : Segment) -> (Double, Double) {
  match self {
    Line(x, y) | Cubic(_, _, _, _, x, y) => (x, y)
  }
}

///|
pub fn Contour::end(self : Contour) -> (Double, Double) {
  if self.segments.is_empty() {
    self.start
  } else {
    self.segments[self.segments.length() - 1].end()
  }
}

///|
fn Path::points_into(self : Path, out : Array[Double]) -> Unit {
  for c in self.contours {
    out.push(c.start.0)
    out.push(c.start.1)
    for s in c.segments {
      match s {
        Line(x, y) => {
          out.push(x)
          out.push(y)
        }
        Cubic(a, b, c, d, x, y) => {
          out.push(a)
          out.push(b)
          out.push(c)
          out.push(d)
          out.push(x)
          out.push(y)
        }
      }
    }
  }
}

///|
fn Path::with_points(self : Path, p : ArrayView[Double]) -> Path {
  let mut i = 0
  let contours = self.contours.map(c => {
    let start = (p[i], p[i + 1])
    i += 2
    let segments = c.segments.map(s => {
      match s {
        Line(_, _) => {
          i += 2
          Segment::Line(p[i - 2], p[i - 1])
        }
        Cubic(_) => {
          i += 6
          Cubic(p[i - 6], p[i - 5], p[i - 4], p[i - 3], p[i - 2], p[i - 1])
        }
      }
    })
    { start, segments, closed: c.closed, }
  })
  { contours, }
}

///|
/// Same contours, closed flags and segment kinds: the paths interpolate
/// point by point (and so does Core Animation).
pub fn Path::same_structure(self : Path, other : Path) -> Bool {
  if self.contours.length() != other.contours.length() {
    return false
  }
  for i, a in self.contours {
    let b = other.contours[i]
    if a.closed != b.closed || a.segments.length() != b.segments.length() {
      return false
    }
    for j, s in a.segments {
      if (s is Line(_, _)) != (b.segments[j] is Line(_, _)) {
        return false
      }
    }
  }
  true
}

///|
fn as_cubic(from : (Double, Double), s : Segment) -> Segment {
  match s {
    Cubic(_) => s
    Line(x, y) => {
      let (x0, y0) = from
      Cubic(
        x0 + (x - x0) / 3.0,
        y0 + (y - y0) / 3.0,
        x0 + 2.0 * (x - x0) / 3.0,
        y0 + 2.0 * (y - y0) / 3.0,
        x,
        y,
      )
    }
  }
}

///|
fn split_half(from : (Double, Double), s : Segment) -> (Segment, Segment) {
  guard s is Cubic(x1, y1, x2, y2, x3, y3) else { abort("split a line") }
  let m = (a : Double, b : Double) => (a + b) / 2.0
  let (x0, y0) = from
  let (ax, ay) = (m(x0, x1), m(y0, y1))
  let (bx, by) = (m(x1, x2), m(y1, y2))
  let (cx, cy) = (m(x2, x3), m(y2, y3))
  let (dx, dy) = (m(ax, bx), m(ay, by))
  let (ex, ey) = (m(bx, cx), m(by, cy))
  let (fx, fy) = (m(dx, ex), m(dy, ey))
  (Cubic(ax, ay, dx, dy, fx, fy), Cubic(ex, ey, cx, cy, x3, y3))
}

///|
fn cubic_contour(c : Contour, closed : Bool) -> Contour {
  let segments = []
  let mut at = c.start
  for s in c.segments {
    segments.push(as_cubic(at, s))
    at = s.end()
  }
  if closed && !c.closed {
    segments.push(as_cubic(at, Line(c.start.0, c.start.1)))
  }
  { start: c.start, segments, closed, }
}

///|
/// Splits the longest segments until the contour has `n` of them.
fn grow(c : Contour, n : Int32) -> Contour {
  let segments = c.segments.copy()
  if segments.is_empty() {
    for _ in 0..<n {
      segments.push(
        Cubic(c.start.0, c.start.1, c.start.0, c.start.1, c.start.0, c.start.1),
      )
    }
    return { start: c.start, segments, closed: c.closed, }
  }
  while segments.length() < n {
    let mut best = 0
    let mut best_len = -1.0
    let mut at = c.start
    let mut best_from = at
    for i, s in segments {
      let (x, y) = s.end()
      let len = ((x - at.0) * (x - at.0) + (y - at.1) * (y - at.1)).sqrt()
      if len > best_len {
        best_len = len
        best = i
        best_from = at
      }
      at = (x, y)
    }
    let (l, r) = split_half(best_from, segments[best])
    segments[best] = l
    segments.insert(best + 1, r)
  }
  { start: c.start, segments, closed: c.closed, }
}

///|
/// Rewrites `a` and `b` (same shapes) to one structure so they morph:
/// lines become cubics, the contour with fewer segments is subdivided,
/// a missing contour is a point at the other's start, and an open contour
/// paired with a closed one gets its closing segment.
pub fn Path::compatible(a : Path, b : Path) -> (Path, Path) {
  let n = if a.contours.length() > b.contours.length() {
    a.contours.length()
  } else {
    b.contours.length()
  }
  let point = (c : Contour) => {
    start: c.start,
    segments: [],
    closed: c.closed,
  }
  let ca = []
  let cb = []
  for i in 0..<n {
    let x = if i < a.contours.length() {
      a.contours[i]
    } else {
      point(b.contours[i])
    }
    let y = if i < b.contours.length() {
      b.contours[i]
    } else {
      point(a.contours[i])
    }
    let closed = x.closed || y.closed
    let x = cubic_contour(x, closed)
    let y = cubic_contour(y, closed)
    let m = if x.segments.length() > y.segments.length() {
      x.segments.length()
    } else {
      y.segments.length()
    }
    ca.push(grow(x, m))
    cb.push(grow(y, m))
  }
  ({ contours: ca, }, { contours: cb, })
}

///|
/// Each contour as a polyline, `steps` points per cubic; closed contours
/// end at their start.
pub fn Path::flatten(
  self : Path,
  steps~ : Int32 = 16,
) -> Array[Array[(Double, Double)]] {
  self.contours.map(c => {
    let out = [c.start]
    let mut at = c.start
    for s in c.segments {
      match s {
        Line(x, y) => out.push((x, y))
        Cubic(x1, y1, x2, y2, x3, y3) =>
          for k in 1..<=steps {
            let t = k.to_double() / steps.to_double()
            let u = 1.0 - t
            let (b0, b1, b2, b3) = (
              u * u * u,
              3.0 * u * u * t,
              3.0 * u * t * t,
              t * t * t,
            )
            out.push(
              (
                b0 * at.0 + b1 * x1 + b2 * x2 + b3 * x3,
                b0 * at.1 + b1 * y1 + b2 * y2 + b3 * y3,
              ),
            )
          }
      }
      at = s.end()
    }
    if c.closed {
      out.push(c.start)
    }
    out
  })
}

///|
/// Non-zero winding test of the filled area (contours are filled closed).
pub fn Path::contains(self : Path, x : Double, y : Double) -> Bool {
  let mut winding = 0
  for poly in self.flatten() {
    let n = poly.length()
    for i in 0..<n {
      let (x0, y0) = poly[i]
      let (x1, y1) = poly[(i + 1) % n]
      if y0 <= y {
        if y1 > y && (x1 - x0) * (y - y0) - (x - x0) * (y1 - y0) > 0.0 {
          winding += 1
        }
      } else if y1 <= y && (x1 - x0) * (y - y0) - (x - x0) * (y1 - y0) < 0.0 {
        winding -= 1
      }
    }
  }
  winding != 0
}

///|
/// Distance from a point to the outline.
pub fn Path::distance(self : Path, x : Double, y : Double) -> Double {
  let mut best = 1.0 / 0.0
  for poly in self.flatten() {
    for i in 0..<(poly.length() - 1) {
      let (ax, ay) = poly[i]
      let (bx, by) = poly[i + 1]
      let (dx, dy) = (bx - ax, by - ay)
      let len2 = dx * dx + dy * dy
      let t = if len2 <= 0.0 {
        0.0
      } else {
        clamp(((x - ax) * dx + (y - ay) * dy) / len2, 0.0, 1.0)
      }
      let (px, py) = (ax + t * dx - x, ay + t * dy - y)
      let d = (px * px + py * py).sqrt()
      if d < best {
        best = d
      }
    }
    if poly.length() == 1 {
      let (px, py) = (poly[0].0 - x, poly[0].1 - y)
      let d = (px * px + py * py).sqrt()
      if d < best {
        best = d
      }
    }
  }
  best
}

///|
pub fn clamp(x : Double, low : Double, high : Double) -> Double {
  if x < low {
    low
  } else if x > high {
    high
  } else {
    x
  }
}

///|
/// Insertion sort by key, keeping the order of equal keys.
pub fn[T] stable_sort(items : Array[T], key : (T) -> Double) -> Unit {
  for i in 1..<items.length() {
    let x = items[i]
    let k = key(x)
    let mut j = i
    while j > 0 && key(items[j - 1]) > k {
      items[j] = items[j - 1]
      j -= 1
    }
    items[j] = x
  }
}
