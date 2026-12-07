///|
/// Frozen-clock Core Animation `presentation_layer` 30fps frame recorder for
/// `MotionUiDemo` (`--record-motion`) and `Kestrel Travel Notebook`
/// (`--record-notebook`).

///|
let record_clock_base : Double = 1000.0

///|
fn pad4(n : Int) -> String {
  if n < 10 {
    "000\{n}"
  } else if n < 100 {
    "00\{n}"
  } else if n < 1000 {
    "0\{n}"
  } else {
    "\{n}"
  }
}

///|
fn freeze_layer_at(layer : @QuartzCore.CALayer, t : Double) -> Unit {
  let timing = layer.as_camediatiming()
  timing.set_speed(0.0)
  timing.set_begin_time(0.0)
  timing.set_time_offset(record_clock_base + t)
}

///|
fn render_presentation_png(
  window : @AppKit.NSWindow,
  root_layer : @QuartzCore.CALayer,
  width : Double,
  height : Double,
  scale : Double,
  out_path : String,
) -> Bool {
  window.display_if_needed()
  @QuartzCore.CATransaction::flush()
  let drawn = match root_layer.presentation_layer() {
    Some(p) => p
    None => root_layer
  }
  let w = (width * scale).ceil().to_int()
  let h = (height * scale).ceil().to_int()
  let pixels = Bytes::make(w * h * 4, b'\x00')
  let space = @CoreGraphics.cg_color_space_create_device_rgb()
  let info : @Objc2Runtime.Bitflags[@CoreGraphics.CGBitmapInfo] = @Objc2Runtime.Bitflags::from_bits(
    @CoreGraphics.kCGImageAlphaPremultipliedLast.to_int64(),
  )
  let made = match space {
    Some(cs) =>
      cs.with_raw(cs => {
        @CoreGraphics.cg_bitmap_context_create(
          pixels,
          w.to_uint64(),
          h.to_uint64(),
          8UL,
          (w * 4).to_uint64(),
          Some(cs),
          info,
        )
      })
    None => None
  }
  guard made is Some(context) else { return false }
  context.with_raw(ctx => {
    // Opaque light backdrop (#F5F5F7) to avoid transparent/black background artifacts.
    @CoreGraphics.cg_context_set_rgb_fill_color(
      Some(ctx),
      0.9608,
      0.9608,
      0.9686,
      1.0,
    )
    @CoreGraphics.cg_context_fill_rect(
      Some(ctx),
      @CoreFoundation.CGRect::new(0.0, 0.0, w.to_double(), h.to_double()),
    )
    if root_layer.is_geometry_flipped() {
      @CoreGraphics.cg_context_translate_ctm(Some(ctx), 0.0, h.to_double())
      @CoreGraphics.cg_context_scale_ctm(Some(ctx), scale, -scale)
    } else {
      @CoreGraphics.cg_context_scale_ctm(Some(ctx), scale, scale)
    }
    drawn.render_in_context(ctx)
    match @CoreGraphics.cg_bitmap_context_create_image(Some(ctx)) {
      Some(image) =>
        image.with_raw(img => {
          let rep = @AppKit.NSBitmapImageRep::new_with_cg_image(img)
          match
            rep.representation_using_type(
              @AppKit.NSBitmapImageFileType::png(),
              properties=@Foundation.NSDictionary::new(),
            ) {
            Some(data) =>
              data.write_to_url_atomically(
                @Foundation.NSURL::file_url_with_path(out_path),
                true,
              )
            None => false
          }
        })
      None => false
    }
  })
}

///|
fn record_motion(out_dir : String) -> Int32 {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
  @UiAppKit.set_app_appearance(app, Some(false))
  let width = 460.0
  let height = 540.0
  let scale = 2.0
  let window = @AppKit.NSWindow::buffered_rect(
    @CoreFoundation.CGRect::new(-4000.0, -4000.0, width, height),
    @AppKit.NSWindowStyleMask::borderless(),
  )
  window.set_alpha_value(0.0)
  window.order_back()
  defer window.close()
  let ui_motion_ref : Ref[@MotionUiNative.AppKitMotion?] = { val: None }
  let host_ref : Ref[@MotionUiNative.MotionHost?] = { val: None }
  let (surface, root) = @UiAppKit.mount_window(window, settings_app(), (), setup=fn(
    s,
  ) {
    ui_motion_ref.val = Some(
      @MotionUiNative.AppKitMotion::attach(s, clock_origin=record_clock_base),
    )
    let h = @MotionUiNative.MotionHost::attach(s)
    h.override_visibility(Some(true))
    host_ref.val = Some(h)
  })
  let ui_motion = ui_motion_ref.val.unwrap()
  let motion_host = host_ref.val.unwrap()
  guard surface.root_nsview().ensure_layer() is Some(root_layer) else {
    println("record-motion FAIL: root NSView has no CALayer")
    return 1
  }
  root.flush()
  root.relayout()
  motion_host.step(0.0)
  freeze_layer_at(root_layer, 0.0)
  window.display_if_needed()
  @QuartzCore.CATransaction::flush()

  let events : Array[(Double, Msg)] = [
    (0.20, ToggleExpand),
    (0.75, SelectTab(1)),
    (1.15, SelectTab(2)),
    (1.50, ToggleBanner),
    (1.90, ToggleBanner),
  ]
  let keyframes : Map[Int, String] = Map([
    (0, "\{out_dir}/kf_01_initial.png"),
    (18, "\{out_dir}/kf_02_expand_mid.png"),
    (52, "\{out_dir}/kf_03_tab1_mid.png"),
    (76, "\{out_dir}/kf_04_tab2_mid.png"),
    (96, "\{out_dir}/kf_05_banner_enter_mid.png"),
    (144, "\{out_dir}/kf_06_settled.png"),
  ])
  let fps = 60.0
  let total_frames = 145
  let mut ev_idx = 0
  for f in 0..<total_frames {
    let t = f.to_double() / fps
    while ev_idx < events.length() && events[ev_idx].0 <= t + 1.0e-6 {
      let (t_ev, msg) = events[ev_idx]
      ev_idx += 1
      freeze_layer_at(root_layer, t_ev)
      ui_motion.backend.set_clock_origin(Some(record_clock_base + t_ev))
      root.send(msg)
      root.flush()
      root.relayout()
      window.display_if_needed()
      @QuartzCore.CATransaction::flush()
    }
    freeze_layer_at(root_layer, t)
    motion_host.step(1.0 / fps)
    let frame_path = "\{out_dir}/frames/frame_\{pad4(f + 1)}.png"
    if !render_presentation_png(
        window, root_layer, width, height, scale, frame_path,
      ) {
      println("record-motion FAIL: could not write \{frame_path}")
      return 1
    }
    if keyframes.get(f) is Some(kf_path) {
      if !render_presentation_png(
          window, root_layer, width, height, scale, kf_path,
        ) {
        println("record-motion FAIL: could not write \{kf_path}")
        return 1
      }
    }
  }
  let st = ui_motion.stats()
  println(
    "record-motion PASS: frames=\{total_frames} fps=60 out=\{out_dir} stats=\{st}",
  )
  0
}

///|
fn record_showcase(out_dir : String) -> Int32 {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
  @UiAppKit.set_app_appearance(app, Some(false))
  let width = 920.0
  let height = 640.0
  let scale = 2.0
  let window = @AppKit.NSWindow::buffered_rect(
    @CoreFoundation.CGRect::new(-4000.0, -4000.0, width, height),
    @AppKit.NSWindowStyleMask::borderless(),
  )
  window.set_alpha_value(0.0)
  window.order_back()
  defer window.close()
  let ui_motion_ref : Ref[@MotionUiNative.AppKitMotion?] = { val: None }
  let host_ref : Ref[@MotionUiNative.MotionHost?] = { val: None }
  let stats_fn = fn() -> @MotionUiNative.MotionStats {
    match ui_motion_ref.val {
      Some(m) => m.stats()
      None => { frame_anims: 0, visual_anims: 0, enter_anims: 0, retire_anims: 0 }
    }
  }
  let (surface, root) = @UiAppKit.mount_window(
    window,
    showcase_app(stats_fn, fn(_slow) { () }),
    (),
    setup=fn(s) {
      ui_motion_ref.val = Some(
        @MotionUiNative.AppKitMotion::attach(s, clock_origin=record_clock_base),
      )
      let h = @MotionUiNative.MotionHost::attach(s)
      h.override_visibility(Some(true))
      host_ref.val = Some(h)
    },
  )
  let ui_motion = ui_motion_ref.val.unwrap()
  let motion_host = host_ref.val.unwrap()
  guard surface.root_nsview().ensure_layer() is Some(root_layer) else {
    println("record-showcase FAIL: root NSView has no CALayer")
    return 1
  }
  root.flush()
  root.relayout()
  motion_host.step(0.0)
  freeze_layer_at(root_layer, 0.0)
  window.display_if_needed()
  @QuartzCore.CATransaction::flush()

  let events : Array[(Double, StudioMsg)] = [
    (0.25, ToggleInspA),
    (0.90, SetAccent(2)),
    (1.45, SelectScene(1)),
    (1.85, AddTask),
    (2.35, RemoveTask(1)),
    (2.95, SelectScene(2)),
    (3.30, ToggleSheet),
    (3.70, PushToast),
    (4.25, ToggleSheet),
    (4.25, DismissTopToast),
  ]
  let keyframes : Map[Int, String] = Map([
    (0, "\{out_dir}/sc_01_initial.png"),
    (24, "\{out_dir}/sc_02_inspector_mid.png"),
    (119, "\{out_dir}/sc_03_list_add_mid.png"),
    (149, "\{out_dir}/sc_04_list_flip_mid.png"),
    (231, "\{out_dir}/sc_05_sheet_toast_mid.png"),
    (288, "\{out_dir}/sc_06_settled.png"),
  ])
  let fps = 60.0
  let total_frames = 289
  let mut ev_idx = 0
  for f in 0..<total_frames {
    let t = f.to_double() / fps
    while ev_idx < events.length() && events[ev_idx].0 <= t + 1.0e-6 {
      let (t_ev, msg) = events[ev_idx]
      ev_idx += 1
      freeze_layer_at(root_layer, t_ev)
      ui_motion.backend.set_clock_origin(Some(record_clock_base + t_ev))
      root.send(msg)
      root.flush()
      root.relayout()
      window.display_if_needed()
      @QuartzCore.CATransaction::flush()
    }
    freeze_layer_at(root_layer, t)
    motion_host.step(1.0 / fps)
    let frame_path = "\{out_dir}/frames/frame_\{pad4(f + 1)}.png"
    if !render_presentation_png(
        window, root_layer, width, height, scale, frame_path,
      ) {
      println("record-showcase FAIL: could not write \{frame_path}")
      return 1
    }
    if keyframes.get(f) is Some(kf_path) {
      if !render_presentation_png(
          window, root_layer, width, height, scale, kf_path,
        ) {
        println("record-showcase FAIL: could not write \{kf_path}")
        return 1
      }
    }
  }
  let st = ui_motion.stats()
  println(
    "record-showcase PASS: frames=\{total_frames} fps=60 out=\{out_dir} stats=\{st}",
  )
  0
}

///|
fn record_notebook(out_dir : String) -> Int32 {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::accessory(),
    ),
  )
  @UiAppKit.set_app_appearance(app, Some(false))
  let width = 1180.0
  let height = 760.0
  let scale = 2.0
  let window = @AppKit.NSWindow::buffered_rect(
    @CoreFoundation.CGRect::new(-4000.0, -4000.0, width, height),
    @AppKit.NSWindowStyleMask::borderless(),
  )
  window.set_alpha_value(0.0)
  window.order_back()
  defer window.close()
  let ui_motion_ref : Ref[@MotionUiNative.AppKitMotion?] = { val: None }
  let (surface, root) = @UiAppKit.mount_window(
    window,
    @app.notebook_app(),
    (),
    setup=fn(s) {
      ui_motion_ref.val = Some(
        @MotionUiNative.AppKitMotion::attach(s, clock_origin=record_clock_base),
      )
    },
  )
  let ui_motion = ui_motion_ref.val.unwrap()
  guard surface.root_nsview().ensure_layer() is Some(root_layer) else {
    println("record-notebook FAIL: root NSView has no CALayer")
    return 1
  }
  root.flush()
  root.relayout()
  freeze_layer_at(root_layer, 0.0)
  window.display_if_needed()
  @QuartzCore.CATransaction::flush()

  let events : Array[(Double, @app.NotebookMsg)] = [
    (0.20, @app.SelectDoc("naples")),
    (0.65, @app.SetSection("All Notes")),
    (1.15, @app.CopySelectedNote),
    (1.60, @app.ToggleSidebar),
    (2.05, @app.SetSection("Tasks")),
  ]
  let keyframes : Map[Int, String] = Map([
    (0, "\{out_dir}/nb_01_initial.png"),
    (18, "\{out_dir}/nb_02_select_doc_mid.png"),
    (46, "\{out_dir}/nb_03_section_pill_mid.png"),
    (76, "\{out_dir}/nb_04_toast_enter_mid.png"),
    (102, "\{out_dir}/nb_05_sidebar_flip_mid.png"),
    (156, "\{out_dir}/nb_06_settled.png"),
  ])
  let fps = 60.0
  let total_frames = 157
  let mut ev_idx = 0
  for f in 0..<total_frames {
    let t = f.to_double() / fps
    while ev_idx < events.length() && events[ev_idx].0 <= t + 1.0e-6 {
      let (t_ev, msg) = events[ev_idx]
      ev_idx += 1
      freeze_layer_at(root_layer, t_ev)
      ui_motion.backend.set_clock_origin(Some(record_clock_base + t_ev))
      root.send(msg)
      root.flush()
      root.relayout()
      window.display_if_needed()
      @QuartzCore.CATransaction::flush()
    }
    freeze_layer_at(root_layer, t)
    let frame_path = "\{out_dir}/frames/frame_\{pad4(f + 1)}.png"
    if !render_presentation_png(
        window, root_layer, width, height, scale, frame_path,
      ) {
      println("record-notebook FAIL: could not write \{frame_path}")
      return 1
    }
    if keyframes.get(f) is Some(kf_path) {
      if !render_presentation_png(
          window, root_layer, width, height, scale, kf_path,
        ) {
        println("record-notebook FAIL: could not write \{kf_path}")
        return 1
      }
    }
  }
  let st = ui_motion.stats()
  println(
    "record-notebook PASS: frames=\{total_frames} fps=60 out=\{out_dir} stats=\{st}",
  )
  0
}
