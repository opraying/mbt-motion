///|
let win_w : Double = 880.0

///|
let win_h : Double = 560.0

///|
let main_w : Double = 600.0

///|
let side_x : Double = 616.0

///|
let side_w : Double = 252.0

///|
fn rect(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> @CoreFoundation.CGRect {
  @CoreFoundation.CGRect::new(x, y, w, h)
}

///|
priv enum Widget {
  CheckBox(@AppKit.NSButton)
  Range(@AppKit.NSSlider, @AppKit.NSTextField)
  Push
  Choice(@AppKit.NSSegmentedControl)
}

///|
/// Where the stage sits in its view: scene origin and scale in view
/// coordinates.
priv struct Placement {
  view : @AppKit.NSView
  x : Double
  y : Double
  scale : Double
}

///|
priv struct Ui {
  live : Bool
  window : @AppKit.NSWindow
  content : @AppKit.NSView
  picker : @AppKit.NSPopUpButton
  play : @AppKit.NSButton
  speed : @AppKit.NSSegmentedControl
  scrub : @AppKit.NSSlider
  time_label : @AppKit.NSTextField
  readout : @AppKit.NSTextField
  about : @AppKit.NSTextField
  mut session : Session
  mut stage : @MotionCa.Stage
  mut pane : Placement?
  mut dynamic : @AppKit.NSView?
  mut widgets : Array[Widget]
  mut controls : Array[Control]
}

///|
fn caption(
  text : String,
  x : Double,
  y : Double,
  w : Double,
  h~ : Double = 18.0,
) -> @AppKit.NSTextField {
  let label = @AppKit.NSTextField::label(text)
  label.as_nsview().set_frame(rect(x, y, w, h))
  label
}

///|
fn action_of(widget : @AppKit.NSControl, f : () -> Unit) -> Unit {
  ignore(widget.on_action(fn(_) { f() }))
}

///|
fn fixed(x : Double) -> String {
  ((x * 100.0).round() / 100.0).to_string()
}

///|
/// Builds the window (not shown) with an empty preview of `example`.
fn Ui::new(live : Bool, example : Item) -> Ui {
  let style = @AppKit.NSWindowStyleMask::titled() |
    @AppKit.NSWindowStyleMask::closable() |
    @AppKit.NSWindowStyleMask::miniaturizable()
  let window = @AppKit.NSWindow::buffered_rect(
    rect(0.0, 0.0, win_w, win_h),
    style,
  )
  window.set_title("mbt-motion preview")
  let content = match window.content_view() {
    Some(v) => v
    None => abort("contentView")
  }
  let add = (v : @AppKit.NSView) => content.add_subview(v)
  let picker = @AppKit.NSPopUpButton::new_with_frame(
    rect(12.0, 522.0, 220.0, 26.0),
  )
  for e in items() {
    picker.add_item_with_title(e.name)
  }
  add(picker.as_nsview())
  let about = caption("", 12.0, 20.0, main_w - 24.0)
  add(about.as_nsview())
  let play = @AppKit.NSButton::button_with_title("Pause")
  play.as_nsview().set_frame(rect(12.0, 82.0, 84.0, 28.0))
  add(play.as_nsview())
  let restart = @AppKit.NSButton::button_with_title("Restart")
  restart.as_nsview().set_frame(rect(104.0, 82.0, 84.0, 28.0))
  add(restart.as_nsview())
  let speed = @AppKit.NSSegmentedControl::segmented_control_with_labels(
    @Foundation.NSArrayOf::from_array(
      speeds.map(s => @Foundation.NSString::of("\{s}x")),
    ),
    tracking_mode=@AppKit.NSSegmentSwitchTracking::select_one(),
  )
  speed.as_nsview().set_frame(rect(200.0, 82.0, 180.0, 28.0))
  add(speed.as_nsview())
  let time_label = caption("", 396.0, 87.0, 196.0)
  add(time_label.as_nsview())
  let scrub = @AppKit.NSSlider::slider_with_value(
    0.0,
    min_value=0.0,
    max_value=1.0,
  )
  scrub.as_nsview().set_frame(rect(12.0, 50.0, main_w - 24.0, 24.0))
  scrub.as_nscontrol().set_continuous(true)
  add(scrub.as_nsview())
  add(caption("Inputs", side_x, 524.0, side_w).as_nsview())
  add(caption("Active states", side_x, 176.0, side_w).as_nsview())
  let readout = caption("", side_x, 12.0, side_w, h=156.0)
  readout.set_maximum_number_of_lines(0)
  add(readout.as_nsview())
  let ui = {
    live,
    window,
    content,
    picker,
    play,
    speed,
    scrub,
    time_label,
    readout,
    about,
    session: Session::new(example),
    // Headless (not live): shaders render into layer contents, which
    // `renderInContext` draws.
    stage: @MotionCa.Stage::new(example.scene, offscreen=!live),
    pane: None,
    dynamic: None,
    widgets: [],
    controls: [],
  }
  action_of(picker.as_nscontrol(), () => {
    guard picker.selected_item() is Some(item) else { return }
    guard find_item(item.title()) is Some(e) else { return }
    ui.load(e, None)
  })
  action_of(play.as_nscontrol(), () => {
    ui.session.clock.playing = !ui.session.clock.playing
    ui.sync_native()
    ui.refresh()
  })
  action_of(restart.as_nscontrol(), () => {
    ui.session.restart()
    ui.session.clock.playing = true
    ui.sync_native()
    ui.refresh()
  })
  action_of(speed.as_nscontrol(), () => {
    ui.session.clock.speed = speeds[speed
      .selected_segment()
      .to_int()
      .clamp(min=0, max=speeds.length() - 1)]
    ui.sync_native()
    ui.refresh()
  })
  action_of(scrub.as_nscontrol(), () => {
    ui.session.clock.playing = false
    ui.session.clock.seek(scrub.as_nscontrol().double_value())
    ui.sync_native()
    ui.refresh()
  })
  ui.load(example, None)
  ui
}

///|
/// Swaps in a new example: scene stage, input controls and clock.
fn Ui::load(self : Ui, example : Item, saved : Saved?) -> Unit {
  if self.dynamic is Some(old) {
    old.remove_from_superview()
  }
  let session = Session::new(example)
  self.session = session
  let scene = example.scene
  if saved is Some(s) {
    session.restore(s.inputs)
    session.clock.seek(s.time)
    session.clock.speed = s.speed
    session.clock.playing = s.playing
  }
  let names = items().map(e => e.name)
  self.picker.select_item_at_index(
    names.search(example.name).unwrap_or(0).to_int64(),
  )
  self.about.set_text(example.about)
  self.scrub.set_max_value(session.clock.length)
  self.speed.set_selected_segment(speed_index(session.clock.speed).to_int64())
  let dynamic = @AppKit.NSView::with_frame(rect(0.0, 0.0, win_w, win_h))
  // Below the fixed transport controls: this view spans the whole window,
  // so on top it would swallow their clicks.
  self.content.add_subview_positioned(
    dynamic,
    @AppKit.NSWindowOrderingMode::below(),
  )
  self.dynamic = Some(dynamic)
  self.stage = @MotionCa.Stage::new(scene, offscreen=!self.live)
  let avail_h = 396.0
  let host_view = @AppKit.NSView::with_frame(rect(0.0, 120.0, main_w, avail_h))
  host_view.set_wants_layer(true)
  dynamic.add_subview(host_view)
  let host = match host_view.layer() {
    Some(layer) => layer
    None => abort("layer-backed view")
  }
  host.set_background_color(Some(@AppKit.NSColor::dark_gray_color().cg_color()))
  let (sw, sh) = scene.size
  let s = @MotionCore.clamp(
    if main_w / sw < avail_h / sh {
      main_w / sw
    } else {
      avail_h / sh
    },
    0.01,
    4.0,
  )
  let ox = (main_w - sw * s) / 2.0
  let oy = (avail_h - sh * s) / 2.0
  let container = self.stage.container
  container.set_position(@CoreFoundation.CGPoint::new(ox, oy))
  container.set_transform({
    ..@QuartzCore.CATransform3D::identity(),
    m11: s,
    m22: s,
  })
  host.add_sublayer(container)
  self.pane = Some({ view: host_view, x: ox, y: oy, scale: s, })
  if self.live {
    self.stage.animate(@MotionLower.plan(scene))
  }
  self.build_controls(dynamic)
  self.sync_native()
  self.refresh()
}

///|
fn Ui::build_controls(self : Ui, dynamic : @AppKit.NSView) -> Unit {
  let list = controls(self.session.example.scene)
  self.controls = list
  self.widgets = []
  let mut y = 490.0
  for control in list {
    let session = self.session
    let name = control.name()
    match control {
      Check(init~, ..) => {
        let b = @AppKit.NSButton::button_with_title(name)
        b.set_button_type(@AppKit.NSButtonType::switch())
        b.set_state(if init { 1L } else { 0L })
        b.as_nsview().set_frame(rect(side_x, y, side_w, 22.0))
        dynamic.add_subview(b.as_nsview())
        action_of(b.as_nscontrol(), () => {
          session.act(control.action(b.state().to_double()))
          self.refresh()
        })
        self.widgets.push(CheckBox(b))
        y -= 30.0
      }
      Button(..) => {
        let b = @AppKit.NSButton::button_with_title("Fire \{name}")
        b.as_nsview().set_frame(rect(side_x, y - 4.0, side_w, 28.0))
        dynamic.add_subview(b.as_nsview())
        action_of(b.as_nscontrol(), () => {
          session.act(control.action(1.0))
          self.refresh()
        })
        self.widgets.push(Push)
        y -= 36.0
      }
      Slider(min~, max~, init~, ..) => {
        let label = caption(name, side_x, y, side_w)
        dynamic.add_subview(label.as_nsview())
        let sl = @AppKit.NSSlider::slider_with_value(
          init,
          min_value=min,
          max_value=max,
        )
        sl.as_nsview().set_frame(rect(side_x, y - 26.0, side_w, 22.0))
        sl.as_nscontrol().set_continuous(true)
        dynamic.add_subview(sl.as_nsview())
        action_of(sl.as_nscontrol(), () => {
          session.act(control.action(sl.as_nscontrol().double_value()))
          self.refresh()
        })
        self.widgets.push(Range(sl, label))
        y -= 56.0
      }
      Segments(cases~, init~, ..) => {
        dynamic.add_subview(caption(name, side_x, y, side_w).as_nsview())
        let seg = @AppKit.NSSegmentedControl::segmented_control_with_labels(
          @Foundation.NSArrayOf::from_array(cases.map(@Foundation.NSString::of)),
          tracking_mode=@AppKit.NSSegmentSwitchTracking::select_one(),
        )
        seg.set_selected_segment(init.to_int64())
        seg.as_nsview().set_frame(rect(side_x, y - 28.0, side_w, 24.0))
        dynamic.add_subview(seg.as_nsview())
        action_of(seg.as_nscontrol(), () => {
          session.act(control.action(seg.selected_segment().to_double()))
          self.refresh()
        })
        self.widgets.push(Choice(seg))
        y -= 60.0
      }
    }
  }
}

///|
/// Native animations follow the clock: running from `t` at the chosen
/// speed, or frozen at `t`.
fn Ui::sync_native(self : Ui) -> Unit {
  if !self.live {
    return
  }
  let clock = self.session.clock
  if clock.playing {
    self.stage.play(from=clock.t)
    self.stage.container.as_camediatiming().set_speed(clock.speed)
  } else {
    self.stage.seek(clock.t)
  }
}

///|
/// Draws the frame at the clock's time and brings every readout and widget
/// in line with the session.
fn Ui::refresh(self : Ui) -> Unit {
  let session = self.session
  let clock = session.clock
  let frame = session.frame()
  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  self.stage.show(frame)
  @QuartzCore.CATransaction::commit()
  self.play.set_title(if clock.playing { "Pause" } else { "Play" })
  self.scrub.as_nscontrol().set_double_value(clock.t)
  self.time_label.set_text("t \{fixed(clock.t)} / \{fixed(clock.length)} s")
  let lines = []
  for s in frame.states {
    lines.push("\{s.0}: \{s.1}")
  }
  if lines.is_empty() {
    lines.push("(no state machine)")
  }
  lines.push("")
  lines.push(
    match self.pointer() {
      Some((x, y)) => {
        let down = (@AppKit.NSEvent::pressed_mouse_buttons() & 1UL) != 0UL
        let hits = frame
          .hit(x, y)
          .map(i => session.example.scene.nodes[i.to_int()].name)
        "pointer \{fixed(x)}, \{fixed(y)}\{if down { " (down)" } else { "" }} over [\{hits.join(", ")}]"
      }
      None => "pointer outside stage"
    },
  )
  for i, input in session.example.scene.inputs {
    lines.push("\{input.name} = \{session.player.input_text(i, clock.t)}")
  }
  self.readout.set_text(lines.join("\n"))
  let values = session.values()
  for i, control in self.controls {
    let value = values.search_by(kv => kv.0 == control.name())
    match (self.widgets[i], control) {
      (CheckBox(b), _) =>
        b.set_state(
          if value is Some(j) && values[j].1 == "true" {
            1L
          } else {
            0L
          },
        )
      (Range(sl, label), _) => {
        let text = match value {
          Some(j) => values[j].1
          None => ""
        }
        sl.as_nscontrol().set_double_value(num(text, 0.0))
        label.set_text("\{control.name()}  \{fixed(num(text, 0.0))}")
      }
      (Choice(seg), Segments(cases~, ..)) =>
        match value {
          Some(j) =>
            seg.set_selected_segment(
              cases.search(values[j].1).unwrap_or(0).to_int64(),
            )
          None => ()
        }
      _ => ()
    }
  }
}

///|
/// Scene coordinates of the mouse if it is over the stage.
fn Ui::pointer(self : Ui) -> (Double, Double)? {
  guard self.pane is Some(p) else { return None }
  let at = p.view.convert_point_from_view(
    self.window.mouse_location_outside_of_event_stream(),
  )
  let size = self.session.example.scene.size
  let x = (at.x - p.x) / p.scale
  let y = size.1 - (at.y - p.y) / p.scale
  if x < 0.0 || y < 0.0 || x > size.0 || y > size.1 {
    None
  } else {
    Some((x, y))
  }
}

///|
fn Ui::saved(self : Ui) -> Saved {
  let clock = self.session.clock
  let frame = self.window.frame()
  {
    example: self.session.example.name,
    time: clock.t,
    speed: clock.speed,
    playing: clock.playing,
    inputs: self.session.values(),
    window: Some((frame.origin.x, frame.origin.y)),
  }
}
