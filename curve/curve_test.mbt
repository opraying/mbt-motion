///|
fn near(a : Double, b : Double, eps~ : Double = 1.0e-6) -> Bool {
  (a - b).abs() < eps
}

///|
test "instant: zero duration is Instant and lands at once" {
  assert_eq(@curve.Curve::timing(0.0), Instant)
  assert_true(@curve.Curve::Instant.is_instant())
  assert_true(@curve.Curve::Instant.progress(0.0) == 1.0)
  assert_eq(@curve.Curve::named("none"), Some(Instant))
}

///|
test "timing: endpoints, delay and ease" {
  let c = @curve.Curve::timing(0.2, ease=Linear, delay=0.1)
  assert_true(c.progress(0.05) == 0.0)
  assert_true(near(c.progress(0.2), 0.5))
  assert_true(c.progress(c.total()) == 1.0)
  assert_true(near(c.total(), 0.3))
  // standard is ease-out: ahead of linear at the midpoint.
  assert_true(@curve.Curve::standard().progress(0.1) > 0.5)
}

///|
test "springs: every preset starts at 0, lands at 1, stays within epsilon at the end" {
  for
    name in [
      "smooth", "snappy", "bouncy", "gentle", "interactive", "soft", "pop",
    ] {
    let c = @curve.Curve::named(name).unwrap()
    assert_true(c.progress(0.0) == 0.0)
    assert_true(c.progress(c.total()) == 1.0)
    // No visible jump when the curve is cut at total().
    assert_true((1.0 - c.progress(c.total() - 1.0e-6)).abs() < 2.0e-3)
  }
}

///|
test "springs: only bouncy and pop overshoot visibly" {
  fn peak(c : @curve.Curve) -> Double {
    let mut p = 0.0
    for i in 0..<=400 {
      p = p.max(c.progress(c.total() * i.to_double() / 400.0))
    }
    p
  }
  assert_true(peak(@curve.Curve::smooth()) <= 1.0 + 1.0e-9)
  assert_true(peak(@curve.Curve::gentle()) <= 1.0 + 1.0e-9)
  assert_true(peak(@curve.Curve::interactive()) <= 1.0 + 1.0e-9)
  assert_true(peak(@curve.Curve::soft()) <= 1.0 + 1.0e-9)
  assert_true(peak(@curve.Curve::snappy()) < 1.01)
  assert_true(peak(@curve.Curve::bouncy()) > 1.03)
  assert_true(peak(@curve.Curve::pop()) > 1.03)
}

///|
test "play_in compresses the same shape" {
  let natural = @curve.Curve::bouncy()
  let fast = natural.played_in(0.2)
  assert_true(near(fast.duration(), 0.2))
  let n = natural.duration()
  for i in 1..<10 {
    let u = i.to_double() / 10.0
    assert_true(
      near(natural.progress(u * n), fast.progress(u * 0.2), eps=1.0e-9),
    )
  }
  // Timing curves are left alone.
  assert_eq(@curve.Curve::standard().played_in(1.0), @curve.Curve::standard())
}

///|
test "settle: analytic estimate bounds the numeric one" {
  for
    s in [
      @core.Spring::new(),
      @core.Spring::with_bounce(duration=0.5, bounce=0.0),
      @core.Spring::new(stiffness=1000.0, damping=500.0, mass=3.0),
      @core.Spring::new(stiffness=900.0, damping=88.0, mass=5.0),
    ] {
    let t = @curve.settle(s)
    let (x, _) = s.motion(-1.0, 0.0, t)
    assert_true(x.abs() < 2.0e-3)
  }
}

///|
test "velocity: starts at rest, positive mid-flight" {
  let c = @curve.Curve::smooth()
  assert_true(c.velocity(c.duration() * 0.3) > 0.0)
  assert_true(
    @curve.Curve::timing(1.0, ease=Linear).velocity(0.5)
    |> near(1.0, eps=1.0e-6),
  )
}
