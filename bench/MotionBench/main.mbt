///|
/// Pure zero-FFI lowering throughput benchmark (`native` + `js`).
fn main {
  let mut total_tracks = 0
  for ex in @MotionExamples.all() {
    let native = @MotionLower.Native::new(ex.scene)
    total_tracks += native.plan.tracks.length()
  }
  let mut ui_keyframes = 0
  let soft = @MotionCurve.Curve::soft(seconds=0.3)
  for i in 0..<100 {
    let anim = @MotionUi.lower_change(
      @MotionUi.Change::new(
        Position,
        from=Point(0.0, 0.0),
        to=Point((i + 1).to_double() * 4.0, 32.0),
        curve=soft,
        mode=Residual,
      ),
    )
    if anim is Some(Keyframes(track~, ..)) {
      ui_keyframes += track.values.length()
    }
  }
  println(
    "MotionBench: lowered \{total_tracks} scene tracks + \{ui_keyframes} UI Hermite keyframes",
  )
}
