///|
/// Replays tracks with Core Animation's timing model (nested levels, key
/// times, per-segment timing functions) and checks them against the core
/// evaluator, so the lowering is exact before any native code runs.
fn level_time(levels : Array[@lower.Level], t : Double) -> Double {
  let mut now = if t > 0.0 { t } else { 0.0 }
  for level in levels {
    now = match level {
      Span(begin, duration) => {
        let x = now - begin
        if x < 0.0 {
          0.0
        } else if x > duration {
          duration
        } else {
          x
        }
      }
      Loop(period) => now % period
    }
  }
  now
}

///|
fn timing_at(timing : @lower.Timing, s : Double) -> Double {
  match timing {
    Linear => s
    Cubic(x1, y1, x2, y2) => @core.ease(@core.Cubic(x1, y1, x2, y2), s)
  }
}

///|
fn lerp_sample(
  a : @lower.Sample,
  b : @lower.Sample,
  u : Double,
) -> @lower.Sample {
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
fn replay(track : @lower.Track, t : Double) -> @lower.Sample {
  let reading = level_time(track.levels, t)
  let p = reading / track.levels[track.levels.length() - 1].duration()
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
  lerp_sample(
    track.values[i],
    track.values[i + 1],
    timing_at(track.timings[i], s),
  )
}

///|
fn distance(a : @lower.Sample, b : @lower.Sample) -> Double {
  let d = (x : Double, y : Double) => (x - y).abs()
  let max = (xs : Array[Double]) => {
    xs.fold(init=0.0, (m, x) => if x > m { x } else { m })
  }
  match (a, b) {
    (Scalar(x), Scalar(y)) => d(x, y)
    (Point(x0, y0), Point(x1, y1)) => max([d(x0, x1), d(y0, y1)])
    (Rgba(r0, g0, b0, a0), Rgba(r1, g1, b1, a1)) =>
      max([d(r0, r1), d(g0, g1), d(b0, b1), d(a0, a1)])
    (Shape(RoundRect(w0, h0, r0)), Shape(RoundRect(w1, h1, r1))) =>
      max([d(w0, w1), d(h0, h1), d(r0, r1)])
    (Shape(Oval(w0, h0)), Shape(Oval(w1, h1))) => max([d(w0, w1), d(h0, h1)])
    _ => if a == b { 0.0 } else { @double.infinity }
  }
}

///|
test "lowered tracks replay to the core evaluator" {
  let names = [
    "launch", "checkout", "deploy", "nested-spans", "loop-in-span", "composed",
  ]
  let failures = []
  for name in names {
    let text = @io.read_text("core/fixtures/\{name}.json")
    guard @json.parse(text) is Object(top) else { fail("fixture \{name}") }
    let scene = @core.decode_scene(top["scene"])
    let plan = @lower.plan(scene)
    if !plan.unsupported.is_empty() {
      failures.push("\{name}: \{plan.unsupported.join("; ")}")
    }
    let mut worst = 0.0
    let end = scene.duration + 1.0
    for k in 0..<=400 {
      // Off-grid times so samples avoid exact key instants.
      let t = end * k.to_double() / 400.0 + 1.0e-4
      let frame = @core.frame(scene, t)
      for track in plan.tracks {
        let want = @lower.expected(scene, frame, track.node)
        guard want.search_by(c => c.0 == track.channel) is Some(i) else {
          failures.push(
            "\{name} \{track.node}: no expected \{track.channel.key_path(scene.nodes[track.node])}",
          )
          continue
        }
        let err = distance(replay(track, t), want[i].1)
        if err > worst {
          worst = err
        }
        if err > 1.0e-9 && failures.length() < 20 {
          failures.push(
            "\{name} t=\{t} \{track.node} \{track.channel.key_path(scene.nodes[track.node])}: error \{err}",
          )
        }
      }
    }
    println(
      "\{name}: \{plan.tracks.length()} tracks, replay max error \{worst}",
    )
  }
  if !failures.is_empty() {
    fail(failures.join("\n"))
  }
}

///|
test "sub_ease keeps the curve" {
  // The middle half of ease-in-out, renormalised, must trace the same values.
  let curve = @core.Cubic(0.42, 0.0, 0.58, 1.0)
  guard @lower.sub_ease(0.42, 0.0, 0.58, 1.0, 0.25, 0.75)
    is Some(Cubic(a, b, c, d)) else {
    fail("no sub curve")
  }
  let e0 = @core.ease(curve, 0.25)
  let e1 = @core.ease(curve, 0.75)
  for i in 0..<=10 {
    let s = i.to_double() / 10.0
    let want = (@core.ease(curve, 0.25 + 0.5 * s) - e0) / (e1 - e0)
    let got = @core.ease(@core.Cubic(a, b, c, d), s)
    assert_true((want - got).abs() < 1.0e-9, msg="s=\{s}: \{got} vs \{want}")
  }
}
