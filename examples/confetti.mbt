///|
/// Handles of the confetti burst, for tests.
pub struct Confetti {
  pop : @motion.TriggerInput
  rect : @motion.Node
  dot : @motion.Node
  tri : @motion.Node
  ribbon : @motion.Node
  fall : @motion.Node
  flash : @motion.Node
  duration : Double
}

///|
/// A one-shot celebration. `pop` fires five replicators from the centre
/// (tumbling rectangles, fast dots, spinning triangles, drawn-on ribbons)
/// plus a flash, and then streamers rain from the top on staggered delays,
/// swaying as they fall. Instances differ in angle, delay and colour tint;
/// everything returns to its hidden base values when the shot ends.
pub fn confetti(
  s : @motion.Builder,
  at~ : (Double, Double),
  name~ : String = "confetti",
) -> Confetti {
  let white = @motion.hex(0xFFFFFF)
  let pop = s.trigger("\{name}.pop")
  // Tumbling rectangles, 14 around the circle.
  let rect = s.rect(
    name="\{name}.rect",
    size=(7.0, 13.0),
    radius=1.5,
    at=(0.0, -22.0),
    fill=Solid(white),
    opacity=0.0,
  )
  let rects = s.replicator(
    name="\{name}.rects",
    count=14,
    at~,
    step_rotation=360.0 / 14.0,
    delay=0.006,
    color=@motion.hex(0xFF4D6A),
    color_step=(0.0, 0.045, 0.025, 0.0),
    children=[rect],
  )
  // Fast dots between them.
  let dot = s.circle(
    name="\{name}.dot",
    radius=3.2,
    at=(0.0, -26.0),
    fill=Solid(white),
    opacity=0.0,
  )
  let dots = s.replicator(
    name="\{name}.dots",
    count=12,
    at~,
    rotation=15.0,
    step_rotation=30.0,
    delay=0.01,
    color=@motion.hex(0xFFD60A),
    color_step=(-0.02, -0.01, 0.06, 0.0),
    children=[dot],
  )
  // Spinning triangles.
  let tri = s.path(
    @motion.Path::polygon([(-5.5, 4.5), (5.5, 4.5), (0.0, -6.5)], closed=true),
    name="\{name}.tri",
    at=(0.0, -30.0),
    fill=Solid(white),
    opacity=0.0,
  )
  let tris = s.replicator(
    name="\{name}.tris",
    count=8,
    at~,
    rotation=22.5,
    step_rotation=45.0,
    delay=0.014,
    color=@motion.hex(0x30D1FF),
    color_step=(0.02, -0.02, 0.0, 0.0),
    children=[tri],
  )
  // Ribbons: an S-curve whose stroke is drawn on and then wiped off.
  let ribbon = s.path(
    @motion.Path::new()
    .move_to(0.0, -24.0)
    .cubic_to(10.0, -40.0, -10.0, -56.0, 0.0, -78.0),
    name="\{name}.ribbon",
    at=(0.0, 0.0),
    stroke=white,
    stroke_width=3.0,
    cap=Round,
    trim=(0.0, 0.0),
  )
  let ribbons = s.replicator(
    name="\{name}.ribbons",
    count=6,
    at~,
    rotation=30.0,
    step_rotation=60.0,
    delay=0.02,
    color=@motion.hex(0xBF5AF2),
    color_step=(0.04, 0.05, -0.04, 0.0),
    children=[ribbon],
  )
  // Rain: each streamer is a group that falls with a swaying rectangle.
  let sway = s.rect(
    name="\{name}.sway",
    size=(6.0, 11.0),
    radius=1.5,
    fill=Solid(white),
  )
  let fall = s.group(name="\{name}.fall", opacity=0.0, children=[sway])
  let rain = s.replicator(
    name="\{name}.rain",
    count=9,
    at=(30.0, -16.0),
    offset=(30.0, 0.0),
    delay=0.09,
    color=@motion.hex(0xFF9F0A),
    color_step=(-0.04, 0.07, 0.1, 0.0),
    children=[fall],
  )
  let flash = s.circle(
    name="\{name}.flash",
    radius=26.0,
    at~,
    fill=Solid(@motion.hex(0xFFFFFF, alpha=0.5)),
    opacity=0.0,
  )
  ignore((rects, dots, tris, ribbons, rain))
  let burst = (n : @motion.Node, far : Double, near : Double, life : Double) => {
    @motion.par([
      n.position.to((0.0, far), from=(0.0, near), dur=life * 0.7, ease=OutCubic),
      @motion.seq([
        n.opacity.to(1.0, from=0.0, dur=0.04, ease=Linear),
        n.opacity.to(1.0, dur=life * 0.45, ease=Linear),
        n.opacity.to(0.0, dur=life * 0.45, ease=In),
      ]),
    ])
  }
  let rect_clip = @motion.par([
    burst(rect, -128.0, -22.0, 1.3),
    rect.rotation.to(540.0, from=0.0, dur=1.3, ease=OutQuad),
    rect.scale_x
    .to(0.15, from=1.0, dur=0.16, ease=InOutSine)
    .repeat(times=8, reverse=true),
  ])
  let dot_clip = @motion.par([
    burst(dot, -156.0, -26.0, 1.0),
    dot.scale.to(0.0, from=1.2, dur=1.0, ease=InQuad),
  ])
  let tri_clip = @motion.par([
    burst(tri, -112.0, -30.0, 1.4),
    tri.rotation.to(-640.0, from=0.0, dur=1.4, ease=InOutQuad),
    tri.scale.to(0.4, from=1.3, dur=1.4, ease=OutQuad),
  ])
  let ribbon_clip = @motion.par([
    ribbon.trim_end.to(1.0, from=0.0, dur=0.35, ease=OutCubic),
    ribbon.trim_start.to(1.0, from=0.0, dur=0.45, ease=InCubic).delay(0.3),
    ribbon.scale.to(1.5, from=0.9, dur=0.8, ease=OutQuad),
  ]).delay(0.05)
  let rain_clip = @motion.par([
    @motion.seq([
      fall.opacity.to(1.0, from=0.0, dur=0.1, ease=Linear),
      fall.opacity.to(1.0, dur=1.4, ease=Linear),
      fall.opacity.to(0.0, dur=0.3, ease=In),
    ]),
    fall.position.to((0.0, 330.0), from=(0.0, 0.0), dur=1.8, ease=InQuad),
    sway.position
    .to((10.0, 0.0), from=(-10.0, 0.0), dur=0.45, ease=InOutSine)
    .repeat(times=2, reverse=true),
    sway.rotation.to(360.0, from=0.0, dur=1.8, ease=Linear),
  ]).delay(0.4)
  let flash_clip = @motion.par([
    flash.scale.to(3.2, from=0.2, dur=0.4, ease=OutCubic),
    flash.opacity.to(0.0, from=0.9, dur=0.4, ease=OutQuad),
  ])
  // The tail lets the last replicated streamer finish: instance i runs
  // i * delay late and the shot only releases when the clip ends.
  let all = @motion.seq([
    @motion.par([
      rect_clip,
      dot_clip.delay(0.04),
      tri_clip.delay(0.08),
      ribbon_clip,
      rain_clip,
      flash_clip,
    ]),
    @motion.wait(0.8),
  ])
  s.on_fire(pop, all)
  let stage = s.rect(
    name="\{name}.stage",
    size=(300.0, 300.0),
    at=(150.0, 150.0),
    fill=hit_fill,
    z=-1,
  )
  s.listen(stage, Click, [pop.fire()])
  { pop, rect, dot, tri, ribbon, fall, flash, duration: all.duration(), }
}

///|
pub fn confetti_scene() -> (@motion.Scene, Confetti) {
  let s = @motion.scene(width=300, height=300, background=pal_bg)
  let c = confetti(s, at=(150.0, 150.0))
  (s.build(), c)
}

///|
/// Fires once, then again while the first is still raining.
pub fn confetti_script(c : Confetti) -> Array[@motion.Event] {
  [@motion.at(0.4, c.pop.fire()), @motion.at(3.0, c.pop.fire())]
}

///|
fn confetti_example() -> Example {
  let (scene, c) = confetti_scene()
  {
    name: "confetti",
    about: "one-shot burst: five replicators of different shapes, paths and tints, then streamers rain down",
    scene,
    script: confetti_script(c),
    cycle: 6.8,
  }
}
