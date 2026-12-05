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
}

///|
fn verify_times(scene : @core.Scene, path : String) -> Array[Double] {
  let times = fixture_times(path)
  let end = scene.duration + 1.0
  for k in 0..<240 {
    times.push(end * k.to_double() / 240.0 + 0.0013)
  }
  // Just after and before whole seconds, where many keys sit. Exact key
  // instants are skipped: there a discrete value depends on float rounding.
  for d in [0.0001, 0.001, 0.003, 0.007] {
    for k in 0..<=scene.duration.ceil().to_int() {
      times.push(k.to_double() + d)
      times.push(k.to_double() - d)
    }
  }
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
/// Runs every fixture scene natively with the clock frozen at many times and
/// compares presentation layers with the core evaluator. Returns the exit code.
fn verify(paths : Array[String]) -> Int32 {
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
  window.order_front()
  let mut failed = false
  for path in paths {
    let name = path
    let scene = load_scene(path) catch {
      err => {
        println("\{name}: \{err}")
        failed = true
        continue
      }
    }
    let plan = @lower.plan(scene)
    if !plan.unsupported.is_empty() {
      println("\{name}: not lowered natively, sampler fallback:")
      for reason in plan.unsupported {
        println("  - \{reason}")
      }
      continue
    }
    let stage = @ca.Stage::new(scene)
    host.add_sublayer(stage.container)
    stage.animate(plan)
    let errors = @ca.Errors::new()
    let times = verify_times(scene, path)
    for t in times {
      stage.seek(t)
      @QuartzCore.CATransaction::flush()
      stage.measure(@core.frame(scene, t), errors)
    }
    stage.container.remove_from_superlayer()
    let parts = []
    let mut ok = errors.flags == 0
    for kind in @ca.kinds {
      let worst = errors.worst_of(kind)
      if worst > tolerances[kind] {
        ok = false
      }
      parts.push("\{kind} \{fmt(worst)}")
    }
    println(
      "\{if ok { "ok  " } else { "FAIL" }} \{name}: \{plan.tracks.length()} tracks, \{times.length()} times; max error \{parts.join(", ")}; discrete mismatches \{errors.flags}",
    )
    if !ok {
      failed = true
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
  if failed {
    1
  } else {
    0
  }
}
