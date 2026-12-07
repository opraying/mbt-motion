///|
/// Records each example, deterministically, to WebP and MP4:
///   film [example...] [--out DIR]
/// Frame i shows scene time i / fps: the sampler sets every layer to
/// `Player::frame`, so nothing depends on wall-clock time. Pointer events of
/// the script become a drawn cursor with click rings; other input changes show
/// a caption.
fn main {
  let args = @env.args()
  let mut out = "docs/film"
  let given : Array[String] = []
  let mut i = 1
  while i < args.length() {
    if args[i] == "--out" && i + 1 < args.length() {
      out = args[i + 1]
      i += 2
      continue
    }
    given.push(args[i])
    i += 1
  }
  let chosen = if given.is_empty() {
    @MotionExamples.all()
  } else {
    let found = given.filter_map(@MotionExamples.find)
    if found.length() != given.length() {
      println(
        "film: unknown example; have \{@MotionExamples.all().map(e => e.name).join(", ")}",
      )
      @env.exit(1)
    }
    found
  }
  ignore(
    @AppKit.ns_app().set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::prohibited(),
    ),
  )
  let env = @Foundation.NSProcessInfo::process_info().environment()
  let options = @FilmAppKit.Options::from_lookup(name => {
    match env.get_str(name) {
      Some(v) => Some(v.to_string())
      None => if name == "FILM_FPS" { Some("60") } else { None }
    }
  }) catch {
    e => {
      println("film: \{e}")
      @env.exit(1)
      return
    }
  }
  let fm = @Foundation.NSFileManager::default_manager()
  fm.create_directory_at_path_with_intermediate_directories(out, true) catch {
    _ => ()
  }
  let quality_set = env.get_str("FILM_WEBP_QUALITY") is Some(_)
  for example in chosen {
    let options = if quality_set {
      options
    } else {
      match webp_quality(example.name) {
        Some(q) => { ..options, webp_quality: q, }
        None => options
      }
    }
    record(example, out, options) catch {
      e => {
        println("film: \{example.name}: \{e}")
        @env.exit(1)
      }
    }
  }
}

///|
fn record(
  example : @MotionExamples.Example,
  out : String,
  options : @FilmAppKit.Options,
) -> Unit raise {
  let scene = example.scene
  let (width, height) = scene.size
  let player = @MotionCore.Player::new(scene)
  // Offscreen: shader nodes render into their layer contents, which
  // `renderInContext` draws (it cannot see `CAMetalLayer` output).
  let stage = @MotionCa.Stage::new(scene, scale=options.scale, offscreen=true)
  let caption = Caption::new(stage.container, width, height, options.scale)
  let pointer = Pointer::from_script(example.script, width, height)
  let notes = captions(example)
  let events = example.script
  let fps = options.fps.to_double()
  let seconds = duration(example, pointer, notes)
  let frames = (seconds * fps).ceil().to_int()
  let cam = @FilmAppKit.Camera::from_renderer(
    size=scene.size,
    rep => draw(rep, stage, height),
    title=example.name,
    options~,
  )
  let mut sent = 0
  for f in 0..<frames {
    let t = f.to_double() / fps
    while sent < events.length() && events[sent].at <= t {
      player.send(events[sent])
      sent += 1
    }
    @QuartzCore.CATransaction::begin()
    @QuartzCore.CATransaction::set_disable_actions(true)
    stage.show(player.frame(t))
    caption.show(notes.iter().find_first(n => t >= n.0 && t < n.0 + note_hold))
    @QuartzCore.CATransaction::commit()
    match pointer.at(t) {
      Some((x, y)) => cam.point_xy(x, y)
      None => cam.hide_cursor()
    }
    cam.tick(click=pointer.clicking(t))
  }
  for path in cam.write("\{out}/\{example.name}") {
    println("film: \{path}")
  }
}

///|
/// Renders the layer tree into `rep` (bottom-left origin, points) flipped to
/// the stage's top-left origin.
fn draw(
  rep : @AppKit.NSBitmapImageRep,
  stage : @MotionCa.Stage,
  height : Double,
) -> Unit raise {
  guard @AppKit.NSGraphicsContext::graphics_context_with_bitmap_image_rep(rep)
    is Some(ctx) else {
    fail("no graphics context for the bitmap")
  }
  let cg = ctx.cg_context()
  @CoreGraphics.cg_context_translate_ctm(Some(cg), 0.0, height)
  @CoreGraphics.cg_context_scale_ctm(Some(cg), 1.0, -1.0)
  stage.container.render_in_context(cg)
  ctx.flush_graphics()
}

///|
/// WebP quality for examples whose frames compress poorly (full-frame
/// gradients, shader noise, many particles), so each recording stays under
/// about 1.5 MB at 60 fps. Others keep the default (85). `FILM_WEBP_QUALITY`
/// overrides this.
fn webp_quality(name : String) -> Int32? {
  match name {
    "glass-card" => Some(60)
    "voice-orb" | "onboarding" | "lab" => Some(70)
    _ => None
  }
}
