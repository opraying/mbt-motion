///|
/// Phase 0 Core Animation spikes (research/motion-05 §8). Headless: an
/// off-screen borderless window, presentation layers read after a flush.
///
///   1. over-damped CASpringAnimation vs the closed forms
///   2. additive geometry animations on a layer-backed NSView in a flipped parent
///   3. when CATransaction completion blocks and animationDidStop fire
let origin : Double = 1000.0

///|
fn ns(s : String) -> @Foundation.NSString {
  @Foundation.NSString::of(s)
}

///|
fn fmt(v : Double) -> String {
  let r = (v * 10000.0).round() / 10000.0
  r.to_string()
}

///|
fn freeze(layer : @QuartzCore.CALayer, t : Double) -> Unit {
  let timing = layer.as_camediatiming()
  timing.set_speed(0.0)
  timing.set_begin_time(0.0)
  timing.set_time_offset(origin + t)
}

///|
fn hold(
  timing : @QuartzCore.CAMediaTiming,
  begin : Double,
  duration : Double,
) -> Unit {
  timing.set_begin_time(origin + begin)
  timing.set_duration(duration)
  if @QuartzCore.k_ca_fill_mode_both() is Some(m) {
    timing.set_fill_mode(m)
  }
}

///|
fn linear() -> @QuartzCore.CAMediaTimingFunction {
  match @QuartzCore.k_ca_media_timing_function_linear() {
    Some(name) => @QuartzCore.CAMediaTimingFunction::function_with_name(name)
    None => abort("linear")
  }
}

///|
fn presentation(layer : @QuartzCore.CALayer) -> @QuartzCore.CALayer {
  match layer.presentation_layer() {
    Some(p) => p
    None => layer
  }
}

///|
fn num(v : Double) -> @Foundation.NSObject {
  @Foundation.NSNumber::number_with_double(v).as_nsobject()
}

///|
fn spring_layer(
  parent : @QuartzCore.CALayer,
  mass : Double,
  stiffness : Double,
  damping : Double,
  overdamping : Bool?,
) -> (@QuartzCore.CALayer, Double) {
  let layer = @QuartzCore.CALayer::new()
  layer.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, 10.0, 10.0))
  parent.add_sublayer(layer)
  let s = @QuartzCore.CASpringAnimation::animation_with_key_path(
    Some(ns("opacity")),
  )
  s.set_mass(mass)
  s.set_stiffness(stiffness)
  s.set_damping(damping)
  if overdamping is Some(on) {
    s.set_allows_overdamping(on)
  }
  s.as_cabasicanimation().set_from_value(Some(num(0.0)))
  s.as_cabasicanimation().set_to_value(Some(num(1.0)))
  s.as_caanimation().set_timing_function(Some(linear()))
  s.as_caanimation().set_removed_on_completion(false)
  let settling = s.settling_duration()
  hold(s.as_camediatiming(), 0.0, 8.0)
  layer.add_animation(s.as_caanimation(), for_key=ns("spike"))
  (layer, settling)
}

///|
fn spike_spring(root : @QuartzCore.CALayer) -> Unit {
  println("== spike 1: CASpringAnimation damping regimes (opacity 0 -> 1)")
  let clock = @QuartzCore.CALayer::new()
  root.add_sublayer(clock)
  let cases : Array[(String, Double, Double, Double)] = [
    ("soft  m3 k1000 c500 (zeta 4.56)", 3.0, 1000.0, 500.0),
    ("over  m1 k100  c40  (zeta 2.00)", 1.0, 100.0, 40.0),
    ("pop   m5 k900  c88  (zeta 0.66)", 5.0, 900.0, 88.0),
  ]
  let times = [0.05, 0.1, 0.2, 0.3, 0.5, 1.0, 2.0]
  for case in cases {
    let (name, m, k, c) = case
    let (plain, settle_plain) = spring_layer(clock, m, k, c, None)
    let (allow, settle_allow) = spring_layer(clock, m, k, c, Some(true))
    let (deny, _) = spring_layer(clock, m, k, c, Some(false))
    let exact = @MotionCore.Spring::new(stiffness=k, damping=c, mass=m)
    let critical = @MotionCore.Spring::new(
      stiffness=k,
      damping=2.0 * (k * m).sqrt(),
      mass=m,
    )
    println(
      "\{name}: settlingDuration default \{fmt(settle_plain)}, allowsOverdamping \{fmt(settle_allow)}",
    )
    println("    t      default  allow=1  allow=0  | closed    critical")
    let mut worst_exact = 0.0
    let mut worst_critical = 0.0
    let mut worst_allow = 0.0
    for t in times {
      freeze(clock, t)
      @QuartzCore.CATransaction::flush()
      let a = presentation(plain).opacity()
      let b = presentation(allow).opacity()
      let d = presentation(deny).opacity()
      let e = exact.progress(t)
      let cr = critical.progress(t)
      worst_exact = worst_exact.max((a - e).abs())
      worst_critical = worst_critical.max((a - cr).abs())
      worst_allow = worst_allow.max((b - e).abs())
      println(
        "    \{fmt(t)}  \{fmt(a)}  \{fmt(b)}  \{fmt(d)}  | \{fmt(e)}  \{fmt(cr)}",
      )
    }
    println(
      "    max |default - closed| \{fmt(worst_exact)}, |default - critical| \{fmt(worst_critical)}, |allow=1 - closed| \{fmt(worst_allow)}",
    )
    plain.remove_from_superlayer()
    allow.remove_from_superlayer()
    deny.remove_from_superlayer()
  }
  clock.remove_from_superlayer()
}

///|
fn additive(
  key_path : String,
  from : @Foundation.NSObject,
  to : @Foundation.NSObject,
  begin : Double,
  duration : Double,
) -> @QuartzCore.CAAnimation {
  let a = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns(key_path)),
  )
  a.set_from_value(Some(from))
  a.set_to_value(Some(to))
  a.as_capropertyanimation().set_additive(true)
  a.as_caanimation().set_timing_function(Some(linear()))
  a.as_caanimation().set_removed_on_completion(false)
  hold(a.as_camediatiming(), begin, duration)
  a.as_caanimation()
}

///|
fn point(x : Double, y : Double) -> @Foundation.NSObject {
  @Foundation.NSValue::value_with_point(@CoreFoundation.CGPoint::new(x, y)).as_nsobject()
}

///|
fn size(w : Double, h : Double) -> @Foundation.NSObject {
  @Foundation.NSValue::value_with_size(@CoreFoundation.CGSize::new(w, h)).as_nsobject()
}

///|
fn keys(layer : @QuartzCore.CALayer) -> String {
  match layer.animation_keys() {
    Some(ks) => ks.to_array().map(k => k.to_string()).join(",")
    None => "(none)"
  }
}

///|
fn describe(label : String, layer : @QuartzCore.CALayer) -> Unit {
  let p = presentation(layer)
  let mp = layer.position()
  let pp = p.position()
  let pb = p.bounds()
  println(
    "    \{label}: model pos (\{fmt(mp.x)}, \{fmt(mp.y)})  presentation pos (\{fmt(pp.x)}, \{fmt(pp.y)}) size (\{fmt(pb.size.width)}, \{fmt(pb.size.height)})  keys [\{keys(layer)}]",
  )
}

///|
fn spike_view(host : @AppKit.NSView, window : @AppKit.NSWindow) -> Unit {
  println(
    "== spike 2: additive geometry on a layer-backed NSView (flipped parent)",
  )
  let parent = @AppKit.NSView::flipped_with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, 400.0, 300.0),
  )
  parent.set_wants_layer(true)
  host.add_subview(parent)
  let child = @AppKit.NSView::flipped_with_frame(
    @CoreFoundation.CGRect::new(10.0, 20.0, 50.0, 30.0),
  )
  child.set_wants_layer(true)
  parent.add_subview(child)
  window.display_if_needed()
  @QuartzCore.CATransaction::flush()
  guard parent.layer() is Some(clock) else { abort("parent layer") }
  guard child.layer() is Some(layer) else { abort("child layer") }
  let a = layer.anchor_point()
  println(
    "    parent geometryFlipped \{clock.is_geometry_flipped()}, child anchor (\{fmt(a.x)}, \{fmt(a.y)})",
  )
  freeze(clock, 0.0)
  describe("frame (10,20,50,30)", layer)
  // Move: the model jumps, an additive residual (old - new) -> 0 plays.
  child.set_frame(@CoreFoundation.CGRect::new(110.0, 60.0, 50.0, 30.0))
  layer.add_animation(
    additive("position", point(-100.0, -40.0), point(0.0, 0.0), 0.0, 1.0),
    for_key=ns("flip.position.1"),
  )
  for t in [0.0, 0.25, 0.5] {
    freeze(clock, t)
    @QuartzCore.CATransaction::flush()
    describe(
      "move t=\{fmt(t)} (expect x \{fmt(110.0 - 100.0 * (1.0 - t))} + w/2)",
      layer,
    )
  }
  // Interrupt at t = 0.5: a second set_frame and a second residual.
  child.set_frame(@CoreFoundation.CGRect::new(210.0, 60.0, 80.0, 30.0))
  layer.add_animation(
    additive("position", point(-100.0 - 15.0, 0.0), point(0.0, 0.0), 0.5, 1.0),
    for_key=ns("flip.position.2"),
  )
  layer.add_animation(
    additive("bounds.size", size(-30.0, 0.0), size(0.0, 0.0), 0.5, 1.0),
    for_key=ns("flip.size.2"),
  )
  for t in [0.5, 0.75, 1.0, 1.5] {
    freeze(clock, t)
    @QuartzCore.CATransaction::flush()
    describe("retarget t=\{fmt(t)}", layer)
  }
  // Does AppKit drop our animations on relayout / resize / redisplay?
  freeze(clock, 0.75)
  window.set_content_size(@CoreFoundation.CGSize::new(500.0, 400.0))
  host.layout_subtree_if_needed()
  window.display_if_needed()
  @QuartzCore.CATransaction::flush()
  describe("after window resize, t=0.75", layer)
  child.set_frame(@CoreFoundation.CGRect::new(210.0, 60.0, 80.0, 30.0))
  parent.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, 500.0, 400.0))
  @QuartzCore.CATransaction::flush()
  describe("after same-frame set_frame + parent resize", layer)
  parent.remove_from_superview()
}

///|
fn pump(seconds : Double) -> Unit {
  @Foundation.NSRunLoop::main_run_loop().run_until_date(
    @Foundation.NSDate::date_with_time_interval_since_now(seconds),
  )
}

///|
fn fade(
  duration : Double,
  keep : Bool,
  log : Array[String],
  label : String,
  t0 : Double,
) -> @QuartzCore.CAAnimation {
  let a = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns("opacity")),
  )
  a.set_from_value(Some(num(1.0)))
  a.set_to_value(Some(num(0.0)))
  a.as_camediatiming().set_duration(duration)
  if keep {
    a.as_caanimation().set_removed_on_completion(false)
    if @QuartzCore.k_ca_fill_mode_forwards() is Some(m) {
      a.as_camediatiming().set_fill_mode(m)
    }
  }
  let delegate = @QuartzCore.CAAnimationDelegate::implement(decl => {
    @QuartzCore.CAAnimationDelegate::on_animation_did_stop(decl, (
      _,
      _,
      finished,
    ) => {
      let dt = @QuartzCore.ca_current_media_time() - t0
      log.push("\{label}: didStop finished=\{finished} at \{fmt(dt)}")
    })
  })
  a.as_caanimation().set_delegate(Some(delegate))
  a.as_caanimation()
}

///|
fn spike_completion(host : @AppKit.NSView, window : @AppKit.NSWindow) -> Unit {
  println(
    "== spike 3: completion block / animationDidStop (0.15 s fade, 0.6 s observed)",
  )
  let root = match host.layer() {
    Some(l) => l
    None => abort("host layer")
  }
  let cases = [
    "plain", "retire-style (forwards, not removed)", "replaced same key at 0.05",
    "removeAllAnimations at 0.05", "layer removed from superlayer at 0.05", "view removed from superview at 0.05",
    "window orderOut at 0.05", "superlayer speed 0 (paused clock)", "layer never in a window",
  ]
  for i, label in cases {
    let log : Array[String] = []
    let view = @AppKit.NSView::flipped_with_frame(
      @CoreFoundation.CGRect::new(0.0, 0.0, 40.0, 40.0),
    )
    view.set_wants_layer(true)
    if i != 8 {
      host.add_subview(view)
    }
    window.display_if_needed()
    @QuartzCore.CATransaction::flush()
    pump(0.05)
    let layer = match view.layer() {
      Some(l) => l
      None => abort("layer")
    }
    if i == 7 {
      root.as_camediatiming().set_speed(0.0)
    }
    let t0 = @QuartzCore.ca_current_media_time()
    @QuartzCore.CATransaction::begin()
    @QuartzCore.CATransaction::set_completion_block(() => {
      let dt = @QuartzCore.ca_current_media_time() - t0
      log.push("\{label}: completion block at \{fmt(dt)}")
    })
    layer.add_animation(fade(0.15, i == 1, log, label, t0), for_key=ns("fade"))
    @QuartzCore.CATransaction::commit()
    pump(0.05)
    match i {
      2 => {
        let other : Array[String] = []
        layer.add_animation(
          fade(0.15, false, other, "replacement", t0),
          for_key=ns("fade"),
        )
      }
      3 => layer.remove_all_animations()
      4 => layer.remove_from_superlayer()
      5 => view.remove_from_superview()
      6 => window.order_out()
      _ => ()
    }
    pump(0.55)
    if log.is_empty() {
      println("    \{label}: NOTHING fired within 0.6 s")
    }
    for line in log {
      println("    \{line}")
    }
    if i == 7 {
      root.as_camediatiming().set_speed(1.0)
      pump(0.3)
      println("    \{label}: after resume -> \{log.length()} callbacks")
    }
    if i == 6 {
      window.order_back()
    }
    view.remove_from_superview()
  }
}

///|
fn main {
  let args = @env.args()
  let only = if args.length() > 1 { args[1] } else { "all" }
  let _ = @AppKit.NSApplication::shared_application()
  let window = @AppKit.NSWindow::buffered_rect(
    @CoreFoundation.CGRect::new(-4000.0, -4000.0, 400.0, 300.0),
    @AppKit.NSWindowStyleMask::borderless(),
  )
  let host = match window.content_view() {
    Some(v) => v
    None => abort("contentView")
  }
  host.set_wants_layer(true)
  let root = match host.layer() {
    Some(layer) => layer
    None => abort("layer-backed view")
  }
  window.set_alpha_value(0.0)
  window.order_back()
  if only == "all" || only == "spring" {
    spike_spring(root)
  }
  if only == "all" || only == "view" {
    spike_view(host, window)
  }
  if only == "all" || only == "completion" {
    spike_completion(host, window)
  }
}
