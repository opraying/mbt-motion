///|
/// Replays tracks with Core Animation's timing model (nested levels, key
/// times, per-segment timing functions) and checks them against the core
/// evaluator, so the lowering is exact before any native code runs.
fn replay(track : @lower.Track, t : Double) -> @lower.Sample {
  let mut now = if t > 0.0 { t } else { 0.0 }
  for level in track.levels {
    now = level.read(now)
  }
  let p = now / track.levels[track.levels.length() - 1].duration()
  let times = track.times
  if track.discrete {
    let mut i = 0
    while i + 1 < track.values.length() && times[i + 1] <= p {
      i += 1
    }
    return track.values[i]
  }
  if p <= times[0] {
    return track.values[0]
  }
  let mut i = 0
  while i + 2 < times.length() && times[i + 1] <= p {
    i += 1
  }
  let span = times[i + 1] - times[i]
  let s = if span <= 0.0 { 1.0 } else { (p - times[i]) / span }
  let s = if s > 1.0 { 1.0 } else { s }
  let u = match track.timings[i] {
    Linear => s
    Cubic(x1, y1, x2, y2) => @core.Ease::Bezier(x1, y1, x2, y2).at(s)
  }
  track.values[i].lerp(track.values[i + 1], u)
}

///|
fn distance(a : @lower.Sample, b : @lower.Sample) -> Double {
  let d = (x : Double, y : Double) => (x - y).abs()
  let most = (xs : Array[Double]) => {
    xs.fold(init=0.0, (m, x) => if x > m { x } else { m })
  }
  match (a, b) {
    (Scalar(x), Scalar(y)) => d(x, y)
    (Point(x0, y0), Point(x1, y1)) => most([d(x0, x1), d(y0, y1)])
    (Rgba(r0, g0, b0, a0), Rgba(r1, g1, b1, a1)) =>
      most([d(r0, r1), d(g0, g1), d(b0, b1), d(a0, a1)])
    (Shape(g), Shape(h)) =>
      match
        (
          @core.Value::Path(g.path()).components(),
          @core.Value::Path(h.path()).components(),
        ) {
        (Some(x), Some(y)) if x.length() == y.length() =>
          most(Array::makei(x.length(), i => d(x[i], y[i])))
        _ => @double.infinity
      }
    _ => if a == b { 0.0 } else { @double.infinity }
  }
}

///|
test "lowered tracks replay to the core evaluator" {
  let scenes = @examples.all().map(e => (e.name, e.scene))
  let failures = []
  for entry in scenes {
    let (name, scene) = entry
    let plan = @lower.plan(scene)
    let player = @core.Player::new(scene)
    let mut worst = 0.0
    for k in 0..<=500 {
      let t = 6.0 * k.to_double() / 500.0 + 1.0e-4
      let frame = player.frame(t)
      for track in plan.tracks {
        let node = frame.node(track.node)
        let want = @lower.expected(node)
        guard want.search_by(c => c.0 == track.channel) is Some(i) else {
          failures.push(
            "\{name} \{track.node}: no expected \{track.channel.key_path(node.kind)}",
          )
          continue
        }
        let err = distance(replay(track, t), want[i].1)
        if err > worst {
          worst = err
        }
        if err > 1.0e-9 && failures.length() < 20 {
          failures.push(
            "\{name} t=\{t} \{node.key} \{track.channel.key_path(node.kind)}: error \{err}",
          )
        }
      }
    }
    println(
      "\{name}: \{plan.tracks.length()} tracks, \{plan.sampled.length()} sampled, replay max error \{worst}",
    )
  }
  if !failures.is_empty() {
    fail(failures.join("\n"))
  }
}

///|
test "gallery lowers every channel natively" {
  let plan = @lower.plan(@examples.gallery())
  // Node 1 is the backdrop rect, so the morphing path is node 3.
  assert_eq(plan.sampled, ["path3.shape: path morph"])
  let channels = plan.tracks.map(t => t.channel)
  for
    c in [
      @lower.Channel::Position,
      Rotation,
      Opacity,
      Hidden,
      Bounds,
      Outline,
      Fill,
      Stroke,
      LineWidth,
      StrokeEnd,
      ShadowOpacity,
      ShadowOffset,
      ShadowRadius,
      Words,
    ] {
    assert_true(channels.contains(c), msg="missing \{c.key_path(Rect)}")
  }
}

///|
test "machine-driven and spring properties go to the sampler" {
  let plan = @lower.plan(@examples.toggle().0)
  assert_eq(plan.tracks.length(), 0)
  assert_true(plan.sampled.contains("switch.knob.position: state machine"))
  let check = @lower.plan(@examples.checkmark().0)
  assert_true(check.sampled.iter().any(s => s.has_prefix("dot.")))
  assert_true(check.sampled.iter().any(s => s.has_prefix("badge.scale_x")))
  assert_true(check.tracks.iter().any(t => t.channel is StrokeEnd))
}

///|
test "sub_ease keeps the curve" {
  let curve = @core.Ease::Bezier(0.42, 0.0, 0.58, 1.0)
  guard @lower.sub_ease(0.42, 0.0, 0.58, 1.0, 0.25, 0.75)
    is Some(Cubic(a, b, c, d)) else {
    fail("no sub curve")
  }
  let e0 = curve.at(0.25)
  let e1 = curve.at(0.75)
  for i in 0..<=10 {
    let s = i.to_double() / 10.0
    let want = (curve.at(0.25 + 0.5 * s) - e0) / (e1 - e0)
    let got = @core.Ease::Bezier(a, b, c, d).at(s)
    assert_true((want - got).abs() < 1.0e-9, msg="s=\{s}: \{got} vs \{want}")
  }
}
