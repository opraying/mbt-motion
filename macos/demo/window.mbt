///|
fn stop_app() -> Unit {
  let app = @AppKit.ns_app()
  app.stop()
  match
    @AppKit.NSEvent::other_event_with_type(
      @AppKit.NSEventTypeApplicationDefined,
      location=@CoreGraphics.CGPoint::new(0.0, 0.0),
      modifier_flags=@Objc2Runtime.Bitflags::new(0L),
      timestamp=0.0,
      window_number=0L,
      context=None,
      subtype=0,
      data1=0L,
      data2=0L,
    ) {
    Some(event) => app.post_event(event, at_start=true)
    None => ()
  }
}

///|
fn install_menu(app : @AppKit.NSApplication) -> Unit {
  let bar = @AppKit.NSMenu::new()
  let item = @AppKit.NSMenuItem::new()
  bar.add_item(item)
  let menu = @AppKit.NSMenu::new()
  menu.add_item(
    @AppKit.NSMenuItem::alloc().init_with_title(
      @Foundation.NSString::of("Quit mbt-motion"),
      action=Some(@Objc2Runtime.sel_register(b"terminate:")),
      key_equivalent=@Foundation.NSString::of("q"),
    ),
  )
  item.set_submenu(Some(menu))
  app.set_main_menu(Some(bar))
}

///|
/// A layer-backed pane showing `stage` scaled to fit, with a caption.
fn pane(
  content : @AppKit.NSView,
  stage : @ca.Stage,
  x : Double,
  width : Double,
  height : Double,
  caption : String,
) -> Unit {
  let rect = @CoreFoundation.CGRect::new
  let view = @AppKit.NSView::with_frame(rect(x, 0.0, width, height - 28.0))
  view.set_wants_layer(true)
  content.add_subview(view)
  let host = match view.layer() {
    Some(layer) => layer
    None => abort("layer-backed view")
  }
  host.set_background_color(Some(@AppKit.NSColor::black_color().cg_color()))
  let (sw, sh) = stage.scene.size
  let avail_h = height - 28.0
  let s = if width / sw < avail_h / sh { width / sw } else { avail_h / sh }
  let container = stage.container
  container.set_position(
    @CoreFoundation.CGPoint::new(
      (width - sw * s) / 2.0,
      (avail_h - sh * s) / 2.0,
    ),
  )
  container.set_transform({
    ..@QuartzCore.CATransform3D::identity(),
    m11: s,
    m22: s,
  })
  host.add_sublayer(container)
  let label = @AppKit.NSTextField::label(caption)
  label.as_nsview().set_frame(rect(x + 10.0, height - 24.0, width - 20.0, 20.0))
  content.add_subview(label.as_nsview())
}

///|
/// Opens the side-by-side window: native Core Animation on the left, the
/// per-frame sampler on the right. Both restart together every cycle.
fn run(scene : @core.Scene, path : String, seconds : Double) -> Unit {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(@AppKit.NSApplicationActivationPolicy::regular()),
  )
  install_menu(app)
  let plan = @lower.plan(scene)
  let native_ok = plan.unsupported.is_empty()
  for reason in plan.unsupported {
    println("sampler fallback: \{reason}")
  }
  for note in plan.notes {
    println("note: \{note}")
  }
  let native = @ca.Stage::new(scene)
  let sampled = @ca.Stage::new(scene)
  let pane_w = 640.0
  let height = pane_w * scene.size.1 / scene.size.0 + 28.0
  let style = @AppKit.NSWindowStyleMask::titled() |
    @AppKit.NSWindowStyleMask::closable() |
    @AppKit.NSWindowStyleMask::miniaturizable()
  let window = @AppKit.NSWindow::buffered_rect(
    @CoreFoundation.CGRect::new(0.0, 0.0, pane_w * 2.0 + 8.0, height),
    style,
  )
  window.set_title("mbt-motion — \{path}")
  let content = match window.content_view() {
    Some(v) => v
    None => abort("contentView")
  }
  let left = if native_ok {
    "Core Animation (native, \{plan.tracks.length()} animations)"
  } else {
    "Native unavailable, sampler fallback: \{plan.unsupported[0]}"
  }
  pane(content, native, 0.0, pane_w, height, left)
  pane(
    content,
    sampled,
    pane_w + 8.0,
    pane_w,
    height,
    "Sampler (core.frame per tick)",
  )
  let controller = @Objc2Runtime.ClassDecl::new("MotionDemoController")
    |> @AppKit.NSWindowDelegate::on_window_will_close(fn(_me, _note) {
      stop_app()
    })
  let delegate = match controller.instance() {
    Some(obj) => obj
    None => abort("controller")
  }
  window.set_delegate(Some(@AppKit.NSWindowDelegate::from_object(delegate)))
  window.center()
  window.make_key_and_order_front()
  app.activate_ignoring_other_apps(true)
  println("window \{window.window_number()}")
  let cycle = scene.duration + 1.0
  let started = Ref(@QuartzCore.ca_current_media_time())
  let launched = started.val
  let restart = fn() {
    started.val = @QuartzCore.ca_current_media_time()
    if native_ok {
      native.play()
    }
  }
  if native_ok {
    native.animate(plan)
    restart()
  }
  let tick = fn(_timer : @Foundation.NSTimer) {
    let now = @QuartzCore.ca_current_media_time()
    if seconds > 0.0 && now - launched >= seconds {
      stop_app()
      return
    }
    if now - started.val >= cycle {
      restart()
    }
    let t = now - started.val
    @QuartzCore.CATransaction::begin()
    @QuartzCore.CATransaction::set_disable_actions(true)
    let frame = @core.frame(scene, t)
    sampled.show(frame)
    if !native_ok {
      native.show(frame)
    }
    @QuartzCore.CATransaction::commit()
  }
  @Dispatch.DispatchQueue::async_main(fn() {
    let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
      1.0 / 60.0,
      true,
      block=tick,
    )
    @Foundation.NSRunLoop::main_run_loop().add_timer(
      timer,
      for_mode="kCFRunLoopCommonModes",
    )
  })
  app.run()
  ignore(delegate)
}
