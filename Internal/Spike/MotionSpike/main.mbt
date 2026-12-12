///|
/// Phase 0 Core Animation spikes (research/motion-05 §8) plus phase-2 blur.
/// Headless: an off-screen borderless window, presentation layers read after
/// a flush. Run with `MotionSpike [all|spring|view|completion|stall|blur]`.
///
///   1. over-damped CASpringAnimation vs the closed forms
///   2. additive geometry animations on a layer-backed NSView in a flipped parent
///   3. when CATransaction completion blocks and animationDidStop fire
///   4. CALayer.filters + CIGaussianBlur: animate inputRadius; stall test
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
fn opt_fmt(v : Double?) -> String {
  match v {
    None => "nil"
    Some(x) => fmt(x)
  }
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

///|
/// Compare Stage::seek vs Stage::play under a main-thread busy stall.
/// Mimics MotionCa clock helpers without building a full Stage.
fn spike_stall(root : @QuartzCore.CALayer) -> Unit {
  println("== spike stall: seek vs play during 400 ms main-thread busy")
  let origin = 1000.0
  fn make_tree() -> (@QuartzCore.CALayer, @QuartzCore.CALayer) {
    let container = @QuartzCore.CALayer::new()
    container.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
    container.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 100.0, 100.0))
    container.set_position(@CoreFoundation.CGPoint::new(0.0, 0.0))
    let child = @QuartzCore.CALayer::new()
    child.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
    child.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 100.0, 100.0))
    child.set_position(@CoreFoundation.CGPoint::new(0.0, 0.0))
    child.set_opacity(0.0)
    container.add_sublayer(child)
    root.add_sublayer(container)
    let anim = @QuartzCore.CABasicAnimation::animation_with_key_path(
      Some(ns("opacity")),
    )
    anim.set_from_value(Some(num(0.0)))
    anim.set_to_value(Some(num(1.0)))
    let timing = anim.as_camediatiming()
    timing.set_begin_time(origin)
    timing.set_duration(2.0)
    if @QuartzCore.k_ca_fill_mode_both() is Some(m) {
      timing.set_fill_mode(m)
    }
    anim.as_caanimation().set_removed_on_completion(false)
    @QuartzCore.CATransaction::begin()
    @QuartzCore.CATransaction::set_disable_actions(true)
    child.add_animation(anim.as_caanimation(), for_key=ns("opacity"))
    @QuartzCore.CATransaction::commit()
    @QuartzCore.CATransaction::flush()
    (container, child)
  }
  fn opacity_of(layer : @QuartzCore.CALayer) -> Double {
    presentation(layer).opacity()
  }
  fn busy(seconds : Double) -> Unit {
    let until = @QuartzCore.ca_current_media_time() + seconds
    let mut x = 1.0
    while @QuartzCore.ca_current_media_time() < until {
      for _ in 0..<1000 {
        x = x * 1.0000001 + 1.0e-9
      }
    }
    let _ = x
  }
  // --- seek path (MotionHost style) ---
  let (c_seek, child_seek) = make_tree()
  let t_seek = c_seek.as_camediatiming()
  t_seek.set_speed(0.0)
  t_seek.set_begin_time(0.0)
  t_seek.set_time_offset(origin + 0.2)
  @QuartzCore.CATransaction::flush()
  let o0 = opacity_of(child_seek)
  busy(0.4)
  @QuartzCore.CATransaction::flush()
  let o1 = opacity_of(child_seek)
  println(
    "  seek(speed=0, t=0.2): opacity before stall=\{fmt(o0)} after 400ms busy=\{fmt(o1)} delta=\{fmt(o1 - o0)}",
  )
  c_seek.remove_from_superlayer()
  // --- play path (Preview / bench style) ---
  let (c_play, child_play) = make_tree()
  let now = @QuartzCore.ca_current_media_time()
  let t_play = c_play.as_camediatiming()
  t_play.set_speed(1.0)
  t_play.set_begin_time(now)
  t_play.set_time_offset(origin + 0.2)
  @QuartzCore.CATransaction::flush()
  let p0 = opacity_of(child_play)
  busy(0.4)
  @QuartzCore.CATransaction::flush()
  let p1 = opacity_of(child_play)
  println(
    "  play(speed=1, from=0.2): opacity before stall=\{fmt(p0)} after 400ms busy=\{fmt(p1)} delta=\{fmt(p1 - p0)}",
  )
  println(
    "  expected: linear opacity over 2s => ~0.1 at t=0.2, ~0.3 after +0.4s if CA keeps running",
  )
  // --- no re-anchor vs lagging re-anchor (Host tick policy) ---
  let (c_hold, child_hold) = make_tree()
  let now2 = @QuartzCore.ca_current_media_time()
  let t_hold = c_hold.as_camediatiming()
  t_hold.set_speed(1.0)
  t_hold.set_begin_time(now2)
  t_hold.set_time_offset(origin + 0.2)
  @QuartzCore.CATransaction::flush()
  busy(0.4)
  @QuartzCore.CATransaction::flush()
  let h0 = opacity_of(child_hold)
  // Leave CA alone (event-driven sync): presentation must stay advanced.
  @QuartzCore.CATransaction::flush()
  let h1 = opacity_of(child_hold)
  println(
    "  after stall, no re-anchor: opacity=\{fmt(h0)} then again=\{fmt(h1)} delta=\{fmt(h1 - h0)}",
  )
  // Old Host policy: every tick play(from=controller) with dt capped at 0.1
  // => controller only +0.1 after a 0.4s stall => snap back.
  let now3 = @QuartzCore.ca_current_media_time()
  t_hold.set_speed(1.0)
  t_hold.set_begin_time(now3)
  t_hold.set_time_offset(origin + 0.3)
  @QuartzCore.CATransaction::flush()
  let h_snap = opacity_of(child_hold)
  println(
    "  re-anchor play(from=0.3) after 0.4s stall (old 0.1s dt cap): opacity=\{fmt(h_snap)} (snap back if << \{fmt(h1)})",
  )
  // New Host policy: catch up controller by full stall (cap 1s) then optional
  // re-anchor only on state change — play(from=0.6) lands near the advanced frame.
  let now4 = @QuartzCore.ca_current_media_time()
  t_hold.set_speed(1.0)
  t_hold.set_begin_time(now4)
  t_hold.set_time_offset(origin + 0.6)
  @QuartzCore.CATransaction::flush()
  let h_ok = opacity_of(child_hold)
  println(
    "  re-anchor play(from=0.6) after catch-up: opacity=\{fmt(h_ok)} (near \{fmt(h1)})",
  )
  c_play.remove_from_superlayer()
  c_hold.remove_from_superlayer()
}

///|
/// Content blur via public `CALayer.filters` + `CIGaussianBlur` (macOS).
/// Answers: does the filter apply, can `inputRadius` be CA-animated, and does
/// that animation keep running through a main-thread stall.
fn spike_blur(host : @AppKit.NSView, root : @QuartzCore.CALayer) -> Unit {
  println("== spike blur: CALayer.filters + CIGaussianBlur")
  host.set_layer_uses_core_image_filters(true)
  println("  layerUsesCoreImageFilters=\{host.layer_uses_core_image_filters()}")

  fn busy(seconds : Double) -> Unit {
    let until = @QuartzCore.ca_current_media_time() + seconds
    let mut x = 1.0
    while @QuartzCore.ca_current_media_time() < until {
      for _ in 0..<1000 {
        x = x * 1.0000001 + 1.0e-9
      }
    }
    let _ = x
  }

  fn make_blur(radius : Double) -> @CoreImage.CIFilter {
    guard @CoreImage.CIFilter::named("CIGaussianBlur") is Some(blur) else {
      abort("CIGaussianBlur missing")
    }
    blur.set_defaults()
    blur.set_name("blur")
    blur.set_input(
      "inputRadius",
      @Foundation.NSNumber::number_with_double(radius),
    )
    blur
  }

  fn attach_filters(layer : @QuartzCore.CALayer, radius : Double) -> Unit {
    let blur = make_blur(radius)
    let arr = @Foundation.NSArray::from_objects([blur.as_nsobject()])
    layer.set_filters(Some(arr))
  }

  fn radius_of(layer : @QuartzCore.CALayer) -> Double? {
    let target = presentation(layer)
    match target.as_nsobject().value_for_key_path("filters.blur.inputRadius") {
      None => None
      Some(obj) =>
        match @Foundation.NSNumber::cast(obj) {
          None => None
          Some(n) => Some(n.double_value())
        }
    }
  }

  fn checker(w : Int32, h : Int32, cell : Int32) -> Bytes {
    Bytes::makei((w * h * 4).to_int(), i => {
      let px = i / 4
      let x = px % w
      let y = px / w
      let on = (x / cell + y / cell) % 2 == 0
      let v = if on { b'\xFF' } else { b'\x00' }
      match i % 4 {
        3 => b'\xFF'
        _ => v
      }
    })
  }

  fn edge_contrast(pixels : Bytes, w : Int32, h : Int32) -> Double {
    // Mean absolute difference between horizontally adjacent pixels (R channel).
    let mut sum = 0.0
    let mut n = 0.0
    for y in 0..<h {
      for x in 0..<(w - 1) {
        let a = pixels[(y * w + x) * 4].to_int().to_double()
        let b = pixels[(y * w + x + 1) * 4].to_int().to_double()
        sum = sum + (a - b).abs()
        n = n + 1.0
      }
    }
    if n == 0.0 {
      0.0
    } else {
      sum / n
    }
  }

  fn render_contrast(subject : @QuartzCore.CALayer, label : String) -> Double? {
    guard @Metal.mtl_create_system_default_device() is Some(device) else {
      println("  \{label}: no Metal device")
      return None
    }
    guard device.new_command_queue() is Some(queue) else {
      println("  \{label}: no command queue")
      return None
    }
    let pw = 64
    let ph = 64
    let format = @Metal.MTLPixelFormat::bgra8_unorm()
    let desc = @Metal.MTLTextureDescriptor::texture2_d_descriptor_with_pixel_format(
      format,
      width=pw.to_uint64(),
      height=ph.to_uint64(),
      mipmapped=false,
    )
    let usage = @Metal.MTLTextureUsage::shader_read() |
      @Metal.MTLTextureUsage::render_target()
    desc.set_usage(usage)
    desc.set_storage_mode(@Metal.MTLStorageMode::shared())
    guard device.new_texture_with_descriptor(desc) is Some(tex) else {
      println("  \{label}: texture alloc failed")
      return None
    }
    let key = match @QuartzCore.k_ca_renderer_metal_command_queue() {
      Some(k) => k
      None => {
        println("  \{label}: missing kCARendererMetalCommandQueue")
        return None
      }
    }
    let opts = @Foundation.NSDictionary::of_pairs(
      [(@Foundation.NSString::of(key), queue)][:],
    )
    let renderer = @QuartzCore.CARenderer::renderer_with_mtl_texture(
      tex,
      options=opts,
    )
    // CARenderer owns a copy of the tree; wrap subject in a fresh root so
    // geometry is self-contained.
    let tree = @QuartzCore.CALayer::new()
    tree.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
    tree.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 64.0))
    tree.set_position(@CoreFoundation.CGPoint::new(0.0, 0.0))
    // Clone visual: reuse the same subject by reparenting briefly.
    let parent = subject.superlayer()
    tree.add_sublayer(subject)
    subject.set_position(@CoreFoundation.CGPoint::new(32.0, 32.0))
    renderer.set_layer(Some(tree))
    renderer.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 64.0))
    @QuartzCore.CATransaction::flush()
    let t = @QuartzCore.ca_current_media_time()
    renderer.begin_frame_at_time(t, time_stamp=@Objc2Runtime.Ptr::null())
    ignore(renderer.update_bounds())
    renderer.render()
    renderer.end_frame()
    let pixels = Bytes::make((pw * ph * 4).to_int(), b'\x00')
    tex.get_bytes(
      pixels,
      bytes_per_row=(pw * 4).to_uint64(),
      from_region=@Metal.MTLRegion::new_2d(
        0UL,
        0UL,
        pw.to_uint64(),
        ph.to_uint64(),
      ),
      mipmap_level=0UL,
    )
    let c = edge_contrast(pixels, pw, ph)
    let mut sum = 0.0
    let mut nz = 0
    for i in 0..<(pw * ph) {
      let r = pixels[i * 4].to_int()
      let g = pixels[i * 4 + 1].to_int()
      let b = pixels[i * 4 + 2].to_int()
      sum = sum + (r + g + b).to_double() / 3.0
      if r + g + b > 0 {
        nz = nz + 1
      }
    }
    let mean = sum / (pw * ph).to_double()
    println("  \{label}: non-zero pixels=\{nz}/\{pw * ph} meanL=\{fmt(mean)}")
    // Restore subject to its previous parent if any.
    subject.remove_from_superlayer()
    match parent {
      Some(p) => p.add_sublayer(subject)
      None => ()
    }
    println("  \{label}: CARenderer edge-contrast=\{fmt(c)} (higher = sharper)")
    Some(c)
  }

  // --- static apply ---
  let sharp = @QuartzCore.CALayer::new()
  sharp.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 64.0))
  sharp.set_position(@CoreFoundation.CGPoint::new(80.0, 80.0))
  ignore(
    sharp.set_contents_rgba8(64, 64, checker(64, 64, 8), premultiplied=true),
  )
  root.add_sublayer(sharp)
  let soft = @QuartzCore.CALayer::new()
  soft.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 64.0))
  soft.set_position(@CoreFoundation.CGPoint::new(200.0, 80.0))
  ignore(
    soft.set_contents_rgba8(64, 64, checker(64, 64, 8), premultiplied=true),
  )
  attach_filters(soft, 8.0)
  root.add_sublayer(soft)
  @QuartzCore.CATransaction::flush()
  let r_soft = radius_of(soft)
  println(
    "  static filters attached: presentation filters.blur.inputRadius=\{opt_fmt(r_soft)} (expect ~8)",
  )
  let c0 = render_contrast(sharp, "no-filter")
  let c1 = render_contrast(soft, "radius=8")
  match (c0, c1) {
    (Some(_a), Some(_b)) =>
      println(
        "  CARenderer note: filtered layer meanL/contrast often collapse to 0 here (blank), so CARenderer is NOT trusted as visual proof of CIFilter",
      )
    _ => println("  CARenderer contrast compare skipped")
  }
  // NSView bitmap path (layerUsesCoreImageFilters): sample checker cells.
  let probe = @AppKit.NSView::flipped_with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, 128.0, 64.0),
  )
  probe.set_wants_layer(true)
  probe.set_layer_uses_core_image_filters(true)
  host.add_subview(probe)
  guard probe.layer() is Some(probe_root) else { abort("probe layer") }
  fn place(
    parent : @QuartzCore.CALayer,
    x : Double,
    radius : Double?,
  ) -> @QuartzCore.CALayer {
    let layer = @QuartzCore.CALayer::new()
    layer.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 64.0))
    layer.set_position(@CoreFoundation.CGPoint::new(x, 32.0))
    ignore(
      layer.set_contents_rgba8(64, 64, checker(64, 64, 8), premultiplied=true),
    )
    if radius is Some(r) {
      attach_filters(layer, r)
    }
    parent.add_sublayer(layer)
    layer
  }
  ignore(place(probe_root, 32.0, None))
  ignore(place(probe_root, 96.0, Some(8.0)))
  @QuartzCore.CATransaction::flush()
  let rect = probe.bounds()
  match probe.bitmap_image_rep_for_caching_display_in_rect(rect) {
    None => println("  NSView cache: no bitmap rep")
    Some(rep) => {
      probe.cache_display_in_rect(rect, to_bitmap_image_rep=rep)
      // Sample a known checker seam: x=8 vs x=9 in left tile; same offsets in right tile.
      fn sample(
        rep : @AppKit.NSBitmapImageRep,
        x : Int64,
        y : Int64,
      ) -> String {
        match rep.color_at_x(x, y~) {
          None => "nil"
          Some(c) => {
            let r = c.red_component()
            let g = c.green_component()
            let b = c.blue_component()
            "(\{fmt(r)},\{fmt(g)},\{fmt(b)})"
          }
        }
      }
      let a = sample(rep, 8L, 8L)
      let b = sample(rep, 9L, 8L)
      let c = sample(rep, 72L, 8L)
      let d = sample(rep, 73L, 8L)
      println(
        "  NSView cache samples: sharp(8,8)=\{a} sharp(9,8)=\{b} blur(72,8)=\{c} blur(73,8)=\{d}",
      )
      println(
        "  (sharp should be near-black/near-white neighbours; blur should be closer mid-greys)",
      )
    }
  }
  probe.remove_from_superview()

  // --- animate radius ---
  let moving = @QuartzCore.CALayer::new()
  moving.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 64.0))
  moving.set_position(@CoreFoundation.CGPoint::new(320.0, 80.0))
  ignore(
    moving.set_contents_rgba8(64, 64, checker(64, 64, 8), premultiplied=true),
  )
  attach_filters(moving, 0.0)
  root.add_sublayer(moving)
  // Model to final value before adding the animation (CA fill semantics).
  moving
  .as_nsobject()
  .set_value_for_key_path(Some(num(20.0)), "filters.blur.inputRadius")
  let anim = @QuartzCore.CABasicAnimation::animation_with_key_path(
    Some(ns("filters.blur.inputRadius")),
  )
  anim.set_from_value(Some(num(0.0)))
  anim.set_to_value(Some(num(20.0)))
  let timing = anim.as_camediatiming()
  timing.set_begin_time(origin)
  timing.set_duration(1.0)
  if @QuartzCore.k_ca_fill_mode_both() is Some(m) {
    timing.set_fill_mode(m)
  }
  anim.as_caanimation().set_removed_on_completion(false)
  anim.as_caanimation().set_timing_function(Some(linear()))
  // Drive with an explicit container clock so seek/play semantics match other spikes.
  let clock = @QuartzCore.CALayer::new()
  clock.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
  clock.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 400.0, 300.0))
  root.add_sublayer(clock)
  clock.add_sublayer(moving)
  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  moving.add_animation(anim.as_caanimation(), for_key=ns("blur-radius"))
  @QuartzCore.CATransaction::commit()
  @QuartzCore.CATransaction::flush()

  // Freeze at t=0 and t=0.5 via container timeOffset.
  let ct = clock.as_camediatiming()
  ct.set_speed(0.0)
  ct.set_begin_time(0.0)
  ct.set_time_offset(origin + 0.0)
  @QuartzCore.CATransaction::flush()
  let r_at_0 = radius_of(moving)
  ct.set_time_offset(origin + 0.5)
  @QuartzCore.CATransaction::flush()
  let r_at_05 = radius_of(moving)
  println(
    "  seek clock: radius@0=\{opt_fmt(r_at_0)} @0.5=\{opt_fmt(r_at_05)} (expect ~0 and ~10)",
  )

  // --- stall while playing ---
  ct.set_speed(1.0)
  let now = @QuartzCore.ca_current_media_time()
  ct.set_begin_time(now)
  ct.set_time_offset(origin + 0.2)
  @QuartzCore.CATransaction::flush()
  let before = radius_of(moving)
  busy(0.4)
  @QuartzCore.CATransaction::flush()
  let after = radius_of(moving)
  println(
    "  play + 400ms busy: radius before=\{opt_fmt(before)} after=\{opt_fmt(after)} (expect ~4 -> ~12 if Render Server keeps animating)",
  )
  match (before, after) {
    (Some(a), Some(b)) => {
      let d = b - a
      if d > 2.0 {
        println(
          "  RESULT: blur radius advanced during stall (delta=\{fmt(d)}) — compositor-side",
        )
      } else if d.abs() < 0.5 {
        println(
          "  RESULT: blur radius frozen during stall (delta=\{fmt(d)}) — main-thread bound",
        )
      } else {
        println("  RESULT: ambiguous delta=\{fmt(d)}")
      }
    }
    _ =>
      println(
        "  RESULT: could not read filters.blur.inputRadius from presentation",
      )
  }

  // BackgroundFilters probe (backdrop path; may no-op on plain layers).
  let back = @QuartzCore.CALayer::new()
  back.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 64.0))
  back.set_position(@CoreFoundation.CGPoint::new(80.0, 200.0))
  let tint = @AppKit.NSColor::color_with_srgb_red(
    1.0,
    green=1.0,
    blue=1.0,
    alpha=0.01,
  )
  back.set_background_color(Some(tint.cg_color()))
  let bfilter = make_blur(10.0)
  back.set_background_filters(
    Some(@Foundation.NSArray::from_objects([bfilter.as_nsobject()])),
  )
  root.add_sublayer(back)
  @QuartzCore.CATransaction::flush()
  let br = match
    presentation(back)
    .as_nsobject()
    .value_for_key_path("backgroundFilters.blur.inputRadius") {
    None => None
    Some(obj) =>
      match @Foundation.NSNumber::cast(obj) {
        None => None
        Some(n) => Some(n.double_value())
      }
  }
  println(
    "  backgroundFilters.blur.inputRadius=\{opt_fmt(br)} (set; visual backdrop not proven here)",
  )

  sharp.remove_from_superlayer()
  soft.remove_from_superlayer()
  clock.remove_from_superlayer()
  back.remove_from_superlayer()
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
  if only == "stall" {
    spike_stall(root)
  }
  if only == "all" || only == "blur" {
    spike_blur(host, root)
  }
}
