///|
/// One native motion view: the NSView ui-native created, the layer tree of its
/// scene, its Core Animation native lowering plan, and the last props delivered.
priv struct Live {
  view : @AppKit.NSView
  props : Map[String, @Ui.PropValue]
  mut dirty : Bool
  mut ctl : @MotionWidget.Controller?
  mut eff_scene : @MotionCore.Scene?
  mut native : @MotionLower.Native?
  mut stage : @MotionCa.Stage?
  mut last_events : Int
  mut bounds : (Double, Double)
}

///|
/// Hosts `motion_view` scenes on one `AppKitSurface`: registers the custom view,
/// lowers native channels onto Core Animation (`@MotionLower.Native` + `@MotionCa.Stage`),
/// and drives display ticks via `NSView::on_display_frame` (60–120 Hz ProMotion
/// display link, zero `NSTimer` polling, automatic idle suspension).
pub struct MotionHost {
  surface : @UiAppKit.AppKitSurface
  priv views : Map[Int32, Live]
  priv mut display_sub : @Objc2Runtime.Subscription?
  priv mut last_tick_ms : Double
  priv mut auto_link : Bool
  priv mut reduce_override : Bool?
  priv mut visible_override : Bool?
}

///|
/// Registers the `"motion"` custom view with `surface`. Must run inside
/// `@UiAppKit.mount_window(..., setup=fn(s) { ... })` before mounting.
pub fn MotionHost::attach(surface : @UiAppKit.AppKitSurface) -> MotionHost {
  let host = {
    surface,
    views: Map([]),
    display_sub: None,
    last_tick_ms: -1.0,
    auto_link: false,
    reduce_override: None,
    visible_override: None,
  }
  surface.define_view(
    view_name,
    @UiNativeReconciler.CustomViewSpec::make(
      create=fn() { host.create() },
      set_prop=fn(id, prop) { host.set_prop(id, prop) },
      measure_leaf=fn(id, _w, _h) { host.measure(id) },
      set_frame=fn(id, _x, _y, w, h) { host.on_frame(id, w, h) },
      on_event=fn(id, ev) { host.on_event(id, ev) },
      destroy=fn(id) { host.destroy(id) },
    ),
  )
  host
}

///|
/// Overrides system Reduce Motion (`Some(true)` = on, `None` = follow macOS Settings).
pub fn MotionHost::override_reduce_motion(
  self : MotionHost,
  reduce : Bool?,
) -> Unit {
  self.reduce_override = reduce
  self.wake_if_needed()
}

///|
/// Overrides visibility detection (`Some(true)` treats offscreen headless views as visible).
pub fn MotionHost::override_visibility(
  self : MotionHost,
  visible : Bool?,
) -> Unit {
  self.visible_override = visible
  self.wake_if_needed()
}

///|
fn MotionHost::create(self : MotionHost) -> Int32 {
  let (id, view) = self.surface.create_custom_view(name=view_name)
  view.set_wants_layer(true)
  self.views[id] = {
    view,
    props: Map([]),
    dirty: false,
    ctl: None,
    eff_scene: None,
    native: None,
    stage: None,
    last_events: -1,
    bounds: (-1.0, -1.0),
  }
  id
}

///|
fn MotionHost::on_frame(
  self : MotionHost,
  id : Int32,
  w : Double,
  h : Double,
) -> Unit {
  guard self.views.get(id) is Some(live) else { return }
  if live.bounds != (w, h) {
    live.bounds = (w, h)
    live.dirty = true
    self.wake_if_needed()
  }
}

///|
fn MotionHost::on_event(
  self : MotionHost,
  id : Int32,
  ev : @UiNativeReconciler.NativeEvent,
) -> Unit {
  guard self.views.get(id) is Some(live) else { return }
  match ev {
    PointerDown(_, _, _)
    | PointerMove(_, _, _)
    | PointerUp(_, _, _)
    | Hover(_) => {
      live.dirty = true
      self.wake_if_needed()
    }
    _ => ()
  }
}

///|
fn MotionHost::set_prop(
  self : MotionHost,
  id : Int32,
  prop : @UiNativeReconciler.NativeProp,
) -> Unit {
  guard prop is CustomProp(key, value) else { return }
  guard self.views.get(id) is Some(live) else { return }
  live.props[key] = value
  live.dirty = true
  self.wake_if_needed()
}

///|
fn MotionHost::measure(self : MotionHost, id : Int32) -> (Double, Double) {
  match self.views.get(id) {
    Some({ props, .. }) =>
      match props.get("controller") {
        Some(Str(cid)) =>
          match registry.get(cid) {
            Some(ctl) => ctl.scene.size
            None => (0.0, 0.0)
          }
        _ => (0.0, 0.0)
      }
    None => (0.0, 0.0)
  }
}

///|
fn MotionHost::destroy(self : MotionHost, id : Int32) -> Unit {
  if self.views.get(id) is Some(live) {
    live.release()
    self.views.remove(id)
  }
  if self.views.is_empty() {
    self.suspend_link()
  }
}

///|
fn Live::release(self : Live) -> Unit {
  if self.stage is Some(stage) {
    stage.container.remove_from_superlayer()
  }
  self.stage = None
  self.native = None
  self.eff_scene = None
  self.ctl = None
  self.last_events = -1
}

///|
fn Live::str(self : Live, key : String) -> String? {
  match self.props.get(key) {
    Some(Str(s)) => Some(s)
    _ => None
  }
}

///|
fn Live::flag(self : Live, key : String, default : Bool) -> Bool {
  match self.props.get(key) {
    Some(Bool(b)) => b
    _ => default
  }
}

///|
fn Live::num(self : Live, key : String, default : Double) -> Double {
  match self.props.get(key) {
    Some(Num(n)) => n
    _ => default
  }
}

///|
fn Live::view_props(self : Live) -> @MotionWidget.Props {
  let rest = self.num("rest_at", -1.0)
  @MotionWidget.Props::new(
    fit=self.str("fit").bind(@MotionWidget.Fit::parse).unwrap_or(Contain),
    alignment=self
      .str("align")
      .bind(@MotionWidget.Alignment::parse)
      .unwrap_or(Center),
    autoplay=self.flag("autoplay", true),
    loop_=self
      .str("loop")
      .bind(@MotionWidget.LoopMode::parse)
      .unwrap_or(Authored),
    paused=self.flag("paused", false),
    rate=self.num("rate", 1.0),
    essential=self.flag("essential", false),
    rest_at?=if rest >= 0.0 { Some(rest) } else { None },
  )
}

///|
fn MotionHost::mount_stage(
  self : MotionHost,
  live : Live,
  ctl : @MotionWidget.Controller,
  reduce : Bool,
) -> Unit {
  if live.stage is Some(old_stage) {
    old_stage.container.remove_from_superlayer()
  }
  let eff = ctl.effective_scene()
  let scale = self.surface.window().backing_scale_factor()
  let sc = if scale > 0.0 { scale } else { 2.0 }
  let (native, stage) = if reduce {
    (None, @MotionCa.Stage::new(eff, scale=sc))
  } else {
    let nat = @MotionLower.Native::new(eff)
    (Some(nat), @MotionCa.Stage::new(eff, native=nat, scale=sc))
  }
  match live.view.ensure_layer() {
    Some(layer) => {
      if layer.is_geometry_flipped() {
        stage.container.set_geometry_flipped(false)
      }
      layer.add_sublayer(stage.container)
    }
    None => ()
  }
  if native is Some(_) {
    stage.start(ctl.player())
  }
  live.eff_scene = Some(eff)
  live.native = native
  live.stage = Some(stage)
  live.last_events = ctl.event_count()
  live.bounds = (-1.0, -1.0)
}

///|
fn MotionHost::apply(self : MotionHost, live : Live) -> Unit {
  live.dirty = false
  guard live.str("controller") is Some(cid) else { return }
  guard registry.get(cid) is Some(ctl) else { return }
  let reduce = self.reduce_motion()
  let ctl_changed = match live.ctl {
    Some(old) => old.id != ctl.id
    None => true
  }
  if ctl_changed {
    live.release()
    live.ctl = Some(ctl)
  }
  let props = live.view_props()
  ctl.configure(props)
  ctl.set_motion(if reduce { Reduced } else { Full })
  for key, value in live.props {
    if key.has_prefix("bool:") {
      if value is Bool(b) {
        ctl.bind_bool(key[5:].to_owned(), b)
      }
    } else if key.has_prefix("number:") {
      if value is Num(n) {
        ctl.bind_number(key[7:].to_owned(), n)
      }
    } else if key.has_prefix("choice:") {
      if value is Str(s) {
        ctl.bind_choice(key[7:].to_owned(), s)
      }
    } else if key.has_prefix("fire:") {
      if value is Num(n) {
        ctl.bind_fire(key[5:].to_owned(), n)
      }
    } else if key == "restart" {
      if value is Num(n) {
        ctl.bind_restart(n)
      }
    }
  }
  let eff = ctl.effective_scene()
  let scene_rebuilt = match live.eff_scene {
    Some(prev) => !physical_equal(prev, eff)
    None => true
  }
  let mode_changed = (reduce && live.native is Some(_)) ||
    (!reduce && live.native is None)
  if ctl_changed || scene_rebuilt || mode_changed || live.stage is None {
    self.mount_stage(live, ctl, reduce)
  }
  if live.view.layer() is Some(layer) {
    let radius = live.num("radius", 0.0)
    layer.set_corner_radius(radius)
    layer.set_masks_to_bounds(true)
  }
}

///|
fn MotionHost::reduce_motion(self : MotionHost) -> Bool {
  match self.reduce_override {
    Some(r) => r
    None =>
      @AppKit.NSWorkspace::shared_workspace().accessibility_display_should_reduce_motion()
  }
}

///|
fn MotionHost::is_visible(self : MotionHost, live : Live) -> Bool {
  if self.visible_override is Some(v) {
    return v
  }
  let b = live.view.bounds()
  if b.size.width <= 0.0 || b.size.height <= 0.0 {
    return false
  }
  if live.view.is_hidden_or_has_hidden_ancestor() {
    return false
  }
  match live.view.window() {
    Some(w) =>
      w.is_visible() &&
      !w.is_miniaturized() &&
      w.occlusion_state().contains(@AppKit.NSWindowOcclusionState::visible())
    None => false
  }
}

///|
/// Return `true` when at least one hosted `motion_view` still needs display ticks.
pub fn MotionHost::has_active_views(self : MotionHost) -> Bool {
  for _, live in self.views {
    if live.dirty {
      return true
    }
    if live.ctl is Some(ctl) && ctl.needs_frame() {
      return true
    }
  }
  false
}

///|
/// Advances every view by `dt` seconds, lowering state-machine transitions onto
/// Core Animation (`Native::react` + `Stage::apply`) and updating the stage clock.
pub fn MotionHost::step(self : MotionHost, dt : Double) -> Unit {
  let reduce = self.reduce_motion()
  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  for _, live in self.views {
    if live.dirty {
      self.apply(live)
    }
    guard live.ctl is Some(ctl) else { continue }
    ctl.set_motion(if reduce { Reduced } else { Full })
    ctl.set_visible(self.is_visible(live))
    let eff_before = ctl.effective_scene()
    if (match live.eff_scene {
        Some(prev) => !physical_equal(prev, eff_before)
        None => true
      }) ||
      (reduce && live.native is Some(_)) ||
      (!reduce && live.native is None) {
      self.mount_stage(live, ctl, reduce)
    }
    guard live.stage is Some(stage) else { continue }
    let prev_t = ctl.time()
    ctl.advance(dt)
    let t = ctl.time()
    match live.native {
      Some(nat) => {
        if t < prev_t {
          self.mount_stage(live, ctl, reduce)
        } else {
          let p = ctl.player()
          while p.next_pass(t) is Some(x) {
            p.advance_to(x)
            stage.apply(nat.react(p, x))
          }
          let ev_len = ctl.event_count()
          if ev_len != live.last_events {
            stage.apply(nat.react(p, t))
            live.last_events = ev_len
          }
        }
        if live.stage is Some(cur_stage) {
          cur_stage.seek(t)
        }
      }
      None => ()
    }
    guard live.stage is Some(active_stage) else { continue }
    let b = live.view.bounds()
    let size = (b.size.width, b.size.height)
    let moved = size != live.bounds
    if moved {
      live.bounds = size
      let props = live.view_props()
      let p = @MotionWidget.placement(
        props.fit,
        props.alignment,
        content=ctl.scene.size,
        bounds=size,
      )
      active_stage.container.set_position(
        @CoreFoundation.CGPoint::new(p.x, p.y),
      )
      active_stage.container.set_transform({
        ..@QuartzCore.CATransform3D::identity(),
        m11: p.scale_x,
        m22: p.scale_y,
      })
    }
    if ctl.needs_frame() || moved {
      active_stage.show(ctl.frame())
      ctl.mark_drawn()
    }
  }
  @QuartzCore.CATransaction::commit()
  if self.auto_link && !self.has_active_views() {
    self.suspend_link()
  }
}

///|
fn MotionHost::ensure_link(self : MotionHost) -> Unit {
  match self.display_sub {
    Some(sub) if sub.is_active() => return
    _ => ()
  }
  self.last_tick_ms = -1.0
  let range = @QuartzCore.CAFrameRateRange::new(60.0, 120.0, 120.0)
  let sub = self.surface
    .root_nsview()
    .on_display_frame(
      fn(ts_ms) {
        let dt = if self.last_tick_ms < 0.0 {
          0.0
        } else {
          ((ts_ms - self.last_tick_ms) / 1000.0).max(0.0).min(0.1)
        }
        self.last_tick_ms = ts_ms
        self.step(dt)
      },
      preferred_frame_rate_range=range,
    )
  if sub.is_active() {
    self.display_sub = Some(sub)
  }
}

///|
fn MotionHost::suspend_link(self : MotionHost) -> Unit {
  match self.display_sub {
    Some(sub) => {
      self.display_sub = None
      sub.cancel()
    }
    None => ()
  }
  self.last_tick_ms = -1.0
}

///|
fn MotionHost::wake_if_needed(self : MotionHost) -> Unit {
  if self.auto_link && self.has_active_views() {
    self.ensure_link()
  }
}

///|
/// Starts unified 60–120 Hz `NSView::on_display_frame` pacing on the surface's
/// root `NSView` (automatically suspends when all scenes settle and wakes on
/// prop/pointer updates — zero `NSTimer` polling).
pub fn MotionHost::start(self : MotionHost) -> Unit {
  self.auto_link = true
  self.ensure_link()
}

///|
/// Stops the display-link subscription on `self`.
pub fn MotionHost::stop(self : MotionHost) -> Unit {
  self.auto_link = false
  self.suspend_link()
}
