///|
/// Tolerances for native-vs-core agreement. Core Animation keeps key times,
/// timing-function control points and opacity in single precision and
/// solves timing curves numerically, so values land within ~1e-5 of the
/// exact answer; these bounds stay far below what can be seen (a Retina
/// pixel is 0.5 pt, an 8-bit colour step is 0.0039).
let tolerances : Map[String, Double] = {
  "position": 0.01,
  "transform": 1.0e-4,
  "opacity": 1.0e-4,
  "size": 0.01,
  "outline": 0.01,
  "color": 1.0e-4,
  "lineWidth": 0.001,
  "trim": 1.0e-4,
  "shadow": 0.01,
  "uniform": 1.0e-6,
}

///|
fn verify_times(example : @examples.Example) -> Array[Double] {
  let times = []
  let end = example.cycle + 1.0
  for k in 0..<300 {
    times.push(end * k.to_double() / 300.0 + 0.0013)
  }
  // Just after and before whole seconds, where many keys sit. Exact key
  // instants are skipped: there a discrete value depends on float rounding.
  for d in [0.0001, 0.001, 0.003, 0.007] {
    for k in 0..<=end.ceil().to_int() {
      times.push(k.to_double() + d)
      times.push(k.to_double() - d)
    }
  }
  let times = times.filter(t => t > 0.0)
  times.sort()
  times
}

///|
fn fmt(x : Double) -> String {
  if x == 0.0 {
    "0"
  } else {
    let e = @math.log10(x.abs()).floor()
    let m = x / @math.pow(10.0, e)
    let digits = (m * 100.0).round() / 100.0
    "\{digits}e\{e.to_int()}"
  }
}

///|
/// Plays each example with its script, the clock frozen at many times, the
/// sampler applied as in the demo, and compares every presentation layer
/// with the core frame. Native tracks are measured separately. Returns the
/// exit code.
fn verify(examples : Array[@examples.Example]) -> Int32 {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
  // Presentation layers exist only for layers committed to a window.
  let window = @AppKit.NSWindow::buffered_rect(
    @CoreFoundation.CGRect::new(-4000.0, -4000.0, 200.0, 200.0),
    @AppKit.NSWindowStyleMask::borderless(),
  )
  let host_view = match window.content_view() {
    Some(v) => v
    None => abort("contentView")
  }
  host_view.set_wants_layer(true)
  let host = match host_view.layer() {
    Some(layer) => layer
    None => abort("layer-backed view")
  }
  window.set_alpha_value(0.0)
  window.order_back()
  let mut failed = false
  for example in examples {
    let scene = example.scene
    let plan = @lower.plan(scene)
    let stage = @ca.Stage::new(scene)
    host.add_sublayer(stage.container)
    stage.animate(plan)
    let native = @ca.Errors::new()
    let all = @ca.Errors::new()
    let times = verify_times(example)
    let player = @core.Player::new(scene)
    let mut next = 0
    for t in times {
      while next < example.script.length() && example.script[next].at <= t {
        player.send(example.script[next])
        next += 1
      }
      let frame = player.frame(t)
      stage.seek(t)
      @QuartzCore.CATransaction::begin()
      @QuartzCore.CATransaction::set_disable_actions(true)
      stage.show(frame)
      @QuartzCore.CATransaction::commit()
      @QuartzCore.CATransaction::flush()
      stage.measure(frame, native, native_only=true)
      stage.measure(frame, all)
    }
    stage.container.remove_from_superlayer()
    let mut ok = native.flags == 0 && all.flags == 0
    let report = (errors : @ca.Errors) => {
      let parts = []
      for kind in @ca.kinds {
        let worst = errors.worst_of(kind)
        if worst > tolerances[kind] {
          ok = false
        }
        parts.push("\{kind} \{fmt(worst)}")
      }
      parts.join(", ")
    }
    let native_line = report(native)
    let all_line = report(all)
    println(
      "\{if ok { "ok  " } else { "FAIL" }} \{example.name}: \{plan.tracks.length()} native tracks, \{plan.sampled.length()} sampled properties, \{times.length()} times",
    )
    println("    native:   \{native_line}")
    println(
      "    rendered: \{all_line}; discrete mismatches \{native.flags + all.flags}",
    )
    if !ok {
      failed = true
      for errors in [native, all] {
        for kind in @ca.kinds {
          if errors.worst_of(kind) > tolerances[kind] {
            println("    worst \{kind} at \{errors.where_of(kind)}")
          }
        }
        for detail in errors.details {
          println("    \{detail}")
        }
      }
    }
  }
  if failed {
    1
  } else {
    0
  }
}
