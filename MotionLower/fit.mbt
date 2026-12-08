///|
/// Keyframes for a smooth function of time on `[t0, t1]`: key times, the
/// function's components at them, and one timing per segment. A segment is
/// a cubic Hermite in time (timing control points at x = 1/3 and 2/3, so the
/// curve's x is time itself) when the function moves along one direction
/// there, else linear. Segments are halved until the keyframed curve stays
/// within `tolerance` of `f` at the checked points.
pub fn fit(
  f : (Double) -> Array[Double],
  t0 : Double,
  t1 : Double,
  tolerance : Double,
) -> (Array[Double], Array[Array[Double]], Array[Timing]) {
  let times = [t0]
  let values = [f(t0)]
  let timings : Array[Timing] = []
  if !(t1 > t0) {
    return (times, values, timings)
  }
  let checks = [0.125, 0.25, 0.5, 0.75, 0.875]
  fn try_fit(
    a : Double,
    fa : Array[Double],
    b : Double,
    fb : Array[Double],
    last : Bool,
  ) -> Timing? {
    let dt = b - a
    let h = dt * 1.0e-4
    let ga = f(a + h)
    let gb = f(b - h)
    let wants = checks.map(s => f(a + s * dt))
    let error = (y : (Double) -> Double) => {
      let mut worst = 0.0
      for k, s in checks {
        let u = y(s)
        for i in 0..<fa.length() {
          let d = (fa[i] + (fb[i] - fa[i]) * u - wants[k][i]).abs()
          if !(d <= worst) {
            worst = d
          }
        }
      }
      worst
    }
    let mut dd = 0.0
    let mut s0 = 0.0
    let mut s1 = 0.0
    for i in 0..<fa.length() {
      let delta = fb[i] - fa[i]
      dd += delta * delta
      s0 += (ga[i] - fa[i]) / h * delta
      s1 += (fb[i] - gb[i]) / h * delta
    }
    if dd > 1.0e-30 {
      let y1 = s0 / dd * dt / 3.0
      let y2 = 1.0 - s1 / dd * dt / 3.0
      if y1.abs() < 50.0 &&
        y2.abs() < 50.0 &&
        error(s => @MotionCore.bezier(y1, y2, s)) <= tolerance {
        return Some(Cubic(1.0 / 3.0, y1, 2.0 / 3.0, y2))
      }
    }
    if error(s => s) <= tolerance || last {
      return Some(Linear)
    }
    None
  }

  fn segment(
    a : Double,
    fa : Array[Double],
    b : Double,
    fb : Array[Double],
    depth : Int32,
  ) -> Unit {
    match try_fit(a, fa, b, fb, depth >= 16) {
      Some(timing) => {
        times.push(b)
        values.push(fb)
        timings.push(timing)
      }
      None => {
        let m = (a + b) / 2.0
        let fm = f(m)
        segment(a, fa, m, fm, depth + 1)
        segment(m, fm, b, fb, depth + 1)
      }
    }
  }

  let n = @cmp.maximum(1, ((t1 - t0) * 30.0).ceil().to_int())
  let mut a = t0
  let mut fa = values[0]
  for k in 1..<=n {
    let b = if k == n {
      t1
    } else {
      t0 + (t1 - t0) * k.to_double() / n.to_double()
    }
    let fb = f(b)
    segment(a, fa, b, fb, 0)
    a = b
    fa = fb
  }
  (times, values, timings)
}

///|
/// Seconds after which a spring released at `(x0, v0)` stays within
/// `epsilon` of rest.
pub fn spring_tail(
  spring : @MotionCore.Spring,
  x0 : Double,
  v0 : Double,
  epsilon : Double,
) -> Double {
  let step = 1.0 / 120.0
  let mut last = 0.0
  for k in 0..<(30 * 120) {
    let t = k.to_double() * step
    if spring.motion(x0, v0, t).0.abs() > epsilon {
      last = t
    }
  }
  last + step
}

///|
/// Components of a sample, in the order `Sample::with_components` reads.
pub fn Sample::components(self : Sample) -> Array[Double] {
  match self {
    Scalar(x) => [x]
    Point(x, y) => [x, y]
    Rgba(r, g, b, a) => [r, g, b, a]
    Flag(_) | Text(_) => []
    Shape(RoundRect(w, h, r)) => [w, h, r]
    Shape(Oval(w, h)) => [w, h]
    Shape(Curve(p)) => @MotionCore.Value::Path(p).components().unwrap_or([])
    Paint(p) => @MotionCore.Value::Paint(p).components().unwrap_or([])
    List(xs) => xs.copy()
    Affine(m) => [m.a, m.b, m.c, m.d, m.e, m.f]
  }
}

///|
pub fn Sample::with_components(self : Sample, c : Array[Double]) -> Sample {
  match self {
    Scalar(_) => Scalar(c[0])
    Point(_, _) => Point(c[0], c[1])
    Rgba(_, _, _, _) => Rgba(c[0], c[1], c[2], c[3])
    Flag(_) | Text(_) => self
    Shape(RoundRect(_, _, _)) =>
      Shape(RoundRect(c[0], c[1], @MotionCore.clamp_radius(c[0], c[1], c[2])))
    Shape(Oval(_, _)) => Shape(Oval(c[0], c[1]))
    Shape(Curve(p)) =>
      Shape(Curve(@MotionCore.Value::Path(p).with_components(c).path()))
    Paint(p) => Paint(@MotionCore.Value::Paint(p).with_components(c).paint())
    List(_) => List(c)
    Affine(_) =>
      Affine({ a: c[0], b: c[1], c: c[2], d: c[3], e: c[4], f: c[5], })
  }
}

///|
fn angle_lerp(a : Double, b : Double, u : Double) -> Double {
  let mut d = b - a
  while d > @math.PI {
    d -= 2.0 * @math.PI
  }
  while d <= -@math.PI {
    d += 2.0 * @math.PI
  }
  a + d * u
}

///|
/// A control point as Core Animation interpolates it: its offset from the
/// on-curve point it belongs to, in polar form (angle the short way round,
/// length linear). A zero offset points at `toward`.
fn polar_handle(
  anchor0 : (Double, Double),
  point0 : (Double, Double),
  toward0 : (Double, Double),
  anchor1 : (Double, Double),
  point1 : (Double, Double),
  toward1 : (Double, Double),
  u : Double,
) -> (Double, Double) {
  let l = (x : Double, y : Double) => x + (y - x) * u
  let polar = (a : (Double, Double), p : (Double, Double), q : (Double, Double)) => {
    let (dx, dy) = (p.0 - a.0, p.1 - a.1)
    let len = (dx * dx + dy * dy).sqrt()
    if len > 0.0 {
      (len, @math.atan2(dy, dx))
    } else {
      (0.0, @math.atan2(q.1 - a.1, q.0 - a.0))
    }
  }
  let (r0, a0) = polar(anchor0, point0, toward0)
  let (r1, a1) = polar(anchor1, point1, toward1)
  let r = l(r0, r1)
  let angle = angle_lerp(a0, a1, u)
  (
    l(anchor0.0, anchor1.0) + r * @math.cos(angle),
    l(anchor0.1, anchor1.1) + r * @math.sin(angle),
  )
}

///|
/// How Core Animation interpolates two paths of one structure (measured on
/// macOS): on-curve points linearly, control points in polar form about
/// their on-curve point.
pub fn ca_mix(
  p : @MotionCore.Path,
  q : @MotionCore.Path,
  u : Double,
) -> @MotionCore.Path {
  guard p.same_structure(q) else { return if u < 1.0 { p } else { q } }
  let l = (a : (Double, Double), b : (Double, Double)) => {
    (a.0 + (b.0 - a.0) * u, a.1 + (b.1 - a.1) * u)
  }
  {
    contours: p.contours.mapi((ci, c) => {
      let d = q.contours[ci]
      let mut from0 = c.start
      let mut from1 = d.start
      let segments = c.segments.mapi((si, s) => {
        let out : @MotionCore.Segment = match (s, d.segments[si]) {
          (Cubic(ax1, ay1, ax2, ay2, ax, ay), Cubic(bx1, by1, bx2, by2, bx, by)) => {
            let (c1x, c1y) = polar_handle(
              from0,
              (ax1, ay1),
              (ax2, ay2),
              from1,
              (bx1, by1),
              (bx2, by2),
              u,
            )
            let (c2x, c2y) = polar_handle(
              (ax, ay),
              (ax2, ay2),
              (ax1, ay1),
              (bx, by),
              (bx2, by2),
              (bx1, by1),
              u,
            )
            let (x, y) = l((ax, ay), (bx, by))
            Cubic(c1x, c1y, c2x, c2y, x, y)
          }
          _ => {
            let (x, y) = l(s.end(), d.segments[si].end())
            Line(x, y)
          }
        }
        from0 = s.end()
        from1 = d.segments[si].end()
        out
      })
      { start: l(c.start, d.start), segments, closed: c.closed, }
    }),
  }
}

///|
/// Largest distance between the control points of two paths of one
/// structure.
fn path_gap(p : @MotionCore.Path, q : @MotionCore.Path) -> Double {
  match
    (
      @MotionCore.Value::Path(p).components(),
      @MotionCore.Value::Path(q).components(),
    ) {
    (Some(a), Some(b)) if a.length() == b.length() => {
      let mut worst = 0.0
      for i = 0; i + 1 < a.length(); i = i + 2 {
        let (dx, dy) = (a[i] - b[i], a[i + 1] - b[i + 1])
        let d = (dx * dx + dy * dy).sqrt()
        if d > worst {
          worst = d
        }
      }
      worst
    }
    _ => 0.0
  }
}

///|
/// Largest gap between Core Animation's and the exact interpolation of
/// two path keyframes.
pub fn polar_error(p : @MotionCore.Path, q : @MotionCore.Path) -> Double {
  let mut worst = 0.0
  for u in [0.25, 0.5, 0.75] {
    let d = path_gap(
      ca_mix(p, q, u),
      @MotionCore.mix(Path(p), Path(q), u).path(),
    )
    if d > worst {
      worst = d
    }
  }
  worst
}

///|
/// The sample as Core Animation interpolates keyframes (paths in polar
/// form, see `ca_mix`).
pub fn Sample::ca_lerp(a : Sample, b : Sample, u : Double) -> Sample {
  match (a, b) {
    (Shape(Curve(p)), Shape(Curve(q))) => Shape(Curve(ca_mix(p, q, u)))
    _ => a.lerp(b, u)
  }
}
