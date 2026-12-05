///|
/// Handles of the download button, for tests.
pub struct Download {
  btn : @motion.Node
  arrow : @motion.Node
  label : @motion.Node
  ring : @motion.Node
  check : @motion.Node
  tap : @motion.TriggerInput
  cancel : @motion.TriggerInput
  duration : Double
}

///|
/// A download button as a state machine: idle (pill) -> loading (the pill
/// morphs into a circle, a ring fills) -> done (green check) -> idle, the
/// last two on exit times. The stop square cancels back to the pill.
pub fn download_button(
  s : @motion.Builder,
  at~ : (Double, Double),
  name~ : String = "download",
) -> Download {
  let (x, y) = at
  let navy = @motion.hex(0x273044)
  let btn = s.rect(
    name="\{name}.btn",
    size=(168.0, 56.0),
    radius=28.0,
    at~,
    fill=Solid(pal_blue),
    shadow=@motion.shadow(color=pal_blue, opacity=0.4, radius=14.0, y=6.0),
  )
  let track = s.circle(
    name="\{name}.track",
    radius=20.0,
    at~,
    stroke=@motion.hex(0xFFFFFF, alpha=0.2),
    stroke_width=3.0,
    opacity=0.0,
  )
  let ring = s.circle(
    name="\{name}.ring",
    radius=20.0,
    at~,
    rotation=-90.0,
    stroke=pal_snow,
    stroke_width=3.0,
    trim=(0.0, 0.0),
    opacity=0.0,
  )
  let stop = s.rect(
    name="\{name}.stop",
    size=(12.0, 12.0),
    radius=3.0,
    at~,
    fill=Solid(pal_snow),
    opacity=0.0,
  )
  let label = s.text(
    "Download",
    name="\{name}.label",
    size=17.0,
    weight=600.0,
    color=pal_snow,
    at=(x + 16.0, y),
    box=(100.0, 24.0),
  )
  let arrow = s.path(
    @motion.Path::new()
    .move_to(0.0, -9.0)
    .line_to(0.0, 7.0)
    .move_to(-6.0, 1.0)
    .line_to(0.0, 7.0)
    .line_to(6.0, 1.0),
    name="\{name}.arrow",
    at=(x - 52.0, y),
    stroke=pal_snow,
    stroke_width=3.0,
    cap=Round,
    join=Round,
  )
  let check = s.path(
    @motion.Path::new()
    .move_to(-10.0, 0.0)
    .line_to(-3.0, 7.0)
    .line_to(10.0, -7.0),
    name="\{name}.check",
    at~,
    stroke=pal_snow,
    stroke_width=4.5,
    cap=Round,
    join=Round,
    trim=(0.0, 0.0),
  )
  let tap = s.trigger("\{name}.tap")
  let cancel = s.trigger("\{name}.cancel")
  let pressed = s.bool("\{name}.pressed")
  let flow = s.layer("\{name}.flow")
  let idle = flow.state("idle", set=[
    btn.size.set((168.0, 56.0)),
    label.opacity.set(1.0),
    arrow.position.set((x - 52.0, y)),
    arrow.opacity.set(1.0),
    track.opacity.set(0.0),
    ring.opacity.set(0.0),
    ring.trim_end.set(0.0),
    stop.opacity.set(0.0),
    stop.visible.set(false),
    check.trim_end.set(0.0),
  ])
  let loading = flow.state(
    "loading",
    set=[
      btn.size.set((56.0, 56.0)),
      label.opacity.set(0.0),
      arrow.position.set((x, y + 12.0)),
      arrow.opacity.set(0.0),
      track.opacity.set(1.0),
      ring.opacity.set(1.0),
      stop.opacity.set(1.0),
      stop.visible.set(true),
      check.trim_end.set(0.0),
    ],
    play=ring.trim_end.to(1.0, from=0.0, dur=2.0, ease=InOutQuad),
  )
  let done = flow.state(
    "done",
    set=[
      btn.size.set((56.0, 56.0)),
      label.opacity.set(0.0),
      arrow.opacity.set(0.0),
      track.opacity.set(0.0),
      ring.opacity.set(0.0),
      ring.trim_end.set(1.0),
      stop.opacity.set(0.0),
      stop.visible.set(false),
    ],
    play=@motion.par([
      check.trim_end.to(1.0, from=0.0, dur=0.35, ease=InOutCubic).delay(0.12),
      @motion.seq([
        btn.scale.to(1.14, dur=0.12, ease=Out),
        btn.scale.to(1.0, ease=@motion.spring(duration=0.5, bounce=0.5)),
      ]),
    ]),
  )
  let morph = @motion.spring(duration=0.5, bounce=0.3)
  // The short dwell stops one tap from chaining through done -> idle -> loading.
  flow.transition(idle, loading, when=[tap.fired()], after=0.05, ease=morph)
  flow.transition(loading, idle, when=[cancel.fired()], ease=morph)
  flow.transition(
    loading,
    done,
    after=2.0,
    ease=@motion.spring(duration=0.45, bounce=0.35),
  )
  flow.transition(done, idle, when=[tap.fired()], ease=morph)
  flow.transition(
    done,
    idle,
    after=1.5,
    ease=@motion.spring(duration=0.55, bounce=0.25),
  )
  // The button colour blends on a plain ease: a spring would overshoot.
  let tint = s.layer("\{name}.tint")
  let paint = (c : @motion.Color) => [btn.color.set(c), btn.shadow_color.set(c)]
  let c_idle = tint.state("idle", set=paint(pal_blue))
  let c_busy = tint.state("loading", set=paint(navy))
  let c_done = tint.state("done", set=paint(pal_green))
  tint.transition(
    c_idle,
    c_busy,
    when=[tap.fired()],
    after=0.05,
    dur=0.3,
    ease=Out,
  )
  tint.transition(c_busy, c_idle, when=[cancel.fired()], dur=0.3, ease=Out)
  tint.transition(c_busy, c_done, after=2.0, dur=0.3, ease=Out)
  tint.transition(c_done, c_idle, when=[tap.fired()], dur=0.3, ease=Out)
  tint.transition(c_done, c_idle, after=1.5, dur=0.4, ease=Out)
  let press = s.layer("\{name}.press")
  let up = press.state("up")
  let down = press.state("down", set=[btn.scale.set(0.94)])
  press.transition(up, down, when=[pressed.is_true()], dur=0.08, ease=Out)
  press.transition(
    down,
    up,
    when=[pressed.is_false()],
    ease=@motion.spring(duration=0.35, bounce=0.4),
  )
  s.listen(btn, Down, [pressed.set(true)])
  s.listen(btn, Up, [pressed.set(false)])
  s.listen(btn, Leave, [pressed.set(false)])
  s.listen(btn, Click, [tap.fire()])
  s.listen(stop, Click, [cancel.fire()])
  { btn, arrow, label, ring, check, tap, cancel, duration: 2.0, }
}

///|
pub fn download() -> (@motion.Scene, Download) {
  let s = @motion.scene(width=240, height=140, background=pal_bg)
  let d = download_button(s, at=(120.0, 70.0))
  (s.build(), d)
}

///|
/// A full download, then a second one cancelled halfway.
pub let download_script : Array[@motion.Event] = [
  ..@motion.click(0.5, 120, 70, hold=0.1),
  ..@motion.click(4.6, 120, 70, hold=0.1),
  ..@motion.click(5.6, 120, 70, hold=0.1),
]

///|
fn download_example() -> Example {
  {
    name: "download-button",
    about: "pill -> circle progress -> check -> pill, exit-time transitions; stop square cancels",
    scene: download().0,
    script: download_script,
    cycle: 7.0,
  }
}
