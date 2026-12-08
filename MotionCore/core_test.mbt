///|
/// Integrates the oscillator numerically (RK4, small steps).
fn integrate(
  s : @MotionCore.Spring,
  x0 : Double,
  v0 : Double,
  t : Double,
) -> (Double, Double) {
  let n = 20000
  let dt = t / n.to_double()
  let acc = (x : Double, v : Double) => {
    (-s.stiffness * x - s.damping * v) / s.mass
  }
  let mut x = x0
  let mut v = v0
  for _ in 0..<n {
    let (k1x, k1v) = (v, acc(x, v))
    let (k2x, k2v) = (
      v + dt / 2.0 * k1v,
      acc(x + dt / 2.0 * k1x, v + dt / 2.0 * k1v),
    )
    let (k3x, k3v) = (
      v + dt / 2.0 * k2v,
      acc(x + dt / 2.0 * k2x, v + dt / 2.0 * k2v),
    )
    let (k4x, k4v) = (v + dt * k3v, acc(x + dt * k3x, v + dt * k3v))
    x = x + dt / 6.0 * (k1x + 2.0 * k2x + 2.0 * k3x + k4x)
    v = v + dt / 6.0 * (k1v + 2.0 * k2v + 2.0 * k3v + k4v)
  }
  (x, v)
}

///|
test "springs are exact in closed form" {
  let springs = [
    @MotionCore.Spring::new(stiffness=300, damping=10),
    @MotionCore.Spring::new(stiffness=100, damping=20),
    @MotionCore.Spring::new(stiffness=100, damping=60, mass=2),
    @MotionCore.Spring::with_bounce(duration=0.4, bounce=0.3),
  ]
  for s in springs {
    for start in [(-1.0, 0.0), (0.5, 3.0), (-2.0, -7.0)] {
      for t in [0.05, 0.3, 1.1] {
        let (x, v) = s.motion(start.0, start.1, t)
        let (nx, nv) = integrate(s, start.0, start.1, t)
        assert_true((x - nx).abs() < 1.0e-9, msg="x \{x} vs \{nx}")
        assert_true((v - nv).abs() < 1.0e-7, msg="v \{v} vs \{nv}")
      }
    }
  }
}

///|
test "bounce maps to damping" {
  let calm = @MotionCore.Spring::with_bounce(duration=0.5, bounce=0.0)
  let bouncy = @MotionCore.Spring::with_bounce(duration=0.5, bounce=0.5)
  let mut calm_max = 0.0
  let mut bouncy_max = 0.0
  for k in 0..<400 {
    let t = k.to_double() / 200.0
    calm_max = @cmp.maximum(calm_max, calm.progress(t))
    bouncy_max = @cmp.maximum(bouncy_max, bouncy.progress(t))
  }
  assert_true(calm_max <= 1.0 + 1.0e-12)
  assert_true(bouncy_max > 1.1)
  let settle = bouncy.settling()
  assert_true((bouncy.progress(settle) - 1.0).abs() < 1.0e-3)
  assert_true((bouncy.progress(settle * 0.5) - 1.0).abs() > 1.0e-3)
}

///|
test "eases" {
  for
    e in [
      @MotionCore.Ease::Linear,
      In,
      Out,
      InOutCubic,
      OutBack,
      Bezier(0.2, 0.0, 0, 1),
    ] {
    assert_eq(e.at(0.0), 0.0)
    assert_eq(e.at(1.0), 1.0)
  }
  assert_true(@MotionCore.Ease::OutBack.at(0.6) > 1.0)
  assert_eq(@MotionCore.Ease::Hold.at(0.99), 0.0)
  let spring = @MotionCore.Ease::Spring(
    @MotionCore.Spring::with_bounce(duration=0.3),
  )
  assert_eq(spring.at(1.0, duration=0.1), 1.0)
  assert_true(spring.at(0.5, duration=0.4) > 0.5)
}

///|
test "repeat levels read like Core Animation groups" {
  let r : @MotionCore.Repeat = {
    begin: 1.0,
    period: 2.0,
    count: 2.0,
    reverse: false,
  }
  assert_eq(r.read(0.5), 0.0)
  assert_eq(r.read(1.5), 0.5)
  assert_eq(r.read(3.5), 0.5)
  assert_eq(r.read(9.0), 2.0)
  let back : @MotionCore.Repeat = {
    begin: 0.0,
    period: 2.0,
    count: 1.5,
    reverse: true,
  }
  assert_eq(back.read(1.0), 1.0)
  assert_eq(back.read(3.0), 1.0)
  assert_eq(back.read(3.5), 0.5)
  assert_eq(back.read(4.5), 0.5)
  assert_eq(back.read(7.0), 0.0)
}

///|
fn tween(
  prop : @MotionCore.Prop,
  to : Double,
  d : Double,
  from? : Double,
) -> @MotionCore.Clip {
  Tween(
    node=1,
    prop~,
    from=from.map(x => @MotionCore.Value::Num(x)),
    to=Num(to),
    duration=d,
    ease=Linear,
  )
}

///|
test "compile chains implicit from values and holds gaps" {
  let clip = @MotionCore.seq([
    tween(Opacity, 0.5, 1.0),
    @MotionCore.wait(1.0),
    tween(Opacity, 1.0, 1.0),
    tween(Opacity, 0.0, 1.0, from=0.2),
  ])
  let tl = @MotionCore.compile(clip)
  let v = (t : Double) => tl.sample(1, Opacity, t, Num(0.9)).unwrap().num()
  assert_eq(v(0.0), 0.9)
  assert_true((v(0.5) - 0.7).abs() < 1.0e-12)
  assert_eq(v(1.5), 0.5)
  assert_eq(v(2.5), 0.75)
  assert_eq(v(3.0), 0.2)
  assert_true((v(3.5) - 0.1).abs() < 1.0e-12)
  assert_eq(v(9.0), 0.0)
  assert_eq(tl.sample(1, Rotation, 1.0, Num(0.0)), None)
}

///|
test "a later domain takes over a property" {
  let clip = @MotionCore.seq([
    tween(ScaleX, 2.0, 1.0, from=0.0),
    tween(ScaleX, 3.0, 1.0).repeat(reverse=true),
  ])
  let tl = @MotionCore.compile(clip)
  assert_eq(tl.tracks.length(), 2)
  let v = (t : Double) => tl.sample(1, ScaleX, t, Num(1.0)).unwrap().num()
  assert_eq(v(0.5), 1.0)
  assert_eq(v(1.5), 2.5)
  assert_eq(v(2.5), 2.5)
  assert_eq(v(3.0), 2.0)
}

///|
test "overlapping tweens are rejected" {
  let clip = @MotionCore.par([
    tween(Opacity, 1.0, 1.0),
    tween(Opacity, 0.0, 1.0).delay(0.5),
  ])
  let bad = Some(@MotionCore.compile(clip)) catch { _ => None }
  assert_true(bad is None)
}

///|
test "paths become compatible without changing shape" {
  let tri = @MotionCore.Path::polygon([(0, 0), (10, 0), (5, 8)])
  let blob = @MotionCore.Path::oval(20, 10)
  let extra = @MotionCore.Path::polygon([(30, 30), (40, 30)], closed=false)
  ignore(extra.move_to(50, 50).line_to(60, 60))
  let (a, b) = @MotionCore.Path::compatible(tri, extra)
  assert_true(a.same_structure(b))
  let (c, d) = @MotionCore.Path::compatible(blob, tri)
  assert_true(c.same_structure(d))
  // Subdivision is exact: the flattened outlines agree.
  for pair in [(tri, d), (blob, c)] {
    let original = pair.0.flatten(steps=64)[0]
    let rewritten = pair.1
    for pt in original {
      assert_true(rewritten.distance(pt.0, pt.1) < 0.02)
    }
  }
  let mid = @MotionCore.mix(Path(c), Path(d), 0.5).path()
  assert_true(mid.same_structure(c))
}

///|
test "paints mix across kinds" {
  let g = @MotionCore.Paint::Linear(start=(0, 0), end=(1, 0), stops=[
    { at: 0, color: @MotionCore.white, },
    { at: 1, color: @MotionCore.black, },
  ])
  let m = @MotionCore.mix(Paint(Solid(@MotionCore.black)), Paint(g), 0.5).paint()
  guard m is Linear(stops~, ..) else { fail("not a gradient") }
  assert_eq(stops[0].color.r, 0.5)
  assert_eq(stops[1].color.r, 0.0)
}

///|
test "matrix inverse" {
  let m = @MotionCore.Matrix::translate(10, 5).multiply(
    @MotionCore.Matrix::rotate_scale(30, 2, 0.5),
  )
  let inv = m.invert().unwrap()
  let (x, y) = inv.apply(m.apply(3, 4).0, m.apply(3, 4).1)
  assert_true((x - 3.0).abs() < 1.0e-12 && (y - 4.0).abs() < 1.0e-12)
}
