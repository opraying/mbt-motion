///|
/// Pure zero-FFI CLI inspector for `opraying/motion` scenes (`native` + `js`).
/// Lists authored examples or prints lowered Core Animation track summaries.
fn main {
  let args = @env.args()
  let query = if args.length() > 1 { Some(args[1]) } else { None }
  for ex in @MotionExamples.all() {
    match query {
      Some(q) if q != "--list" && q != ex.name => continue
      _ => ()
    }
    let lowered = @MotionLower.Native::new(ex.scene)
    let player = @MotionCore.Player::new(ex.scene)
    let f0 = player.frame(0.0)
    println(
      "\{ex.name}: \{f0.nodes.length()} nodes, \{lowered.plan.tracks.length()} static tracks, \{lowered.live.length()} live channels — \{ex.about}",
    )
  }
}
