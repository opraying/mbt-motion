///|
/// Pure zero-FFI CLI inspector for `opraying/motion` scenes (`native` + `js`).
/// Lists authored examples or prints lowered Core Animation track summaries.
fn main {
  let args = @env.args()
  if args.length() > 1 && args[1] == "facts" {
    facts(args[2:].to_owned())
    return
  }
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

///|
fn round3(x : Double) -> Double {
  (x * 1000.0).round() / 1000.0
}

///|
fn show_box(b : @MotionQuery.Box?) -> String {
  match b {
    Some(b) =>
      "[\{round3(b.left)}, \{round3(b.top)}] .. [\{round3(b.right)}, \{round3(b.bottom)}]"
    None => "nothing drawn"
  }
}

///|
fn show_spans(spans : Array[@MotionQuery.Interval]) -> String {
  if spans.is_empty() {
    "never"
  } else {
    spans.map(i => "[\{round3(i.from)}, \{round3(i.to)}]").join(" ")
  }
}

///|
fn parse_time(s : String) -> Double {
  @string.parse_double(s) catch {
    _ => {
      println("bad time '\{s}'")
      0.0
    }
  }
}

///|
/// `facts <example> [--until T] [--at T] [node...]`: bounds of nodes at one
/// time, when each draws, and interval facts (on stage, pairs apart).
fn facts(args : Array[String]) -> Unit {
  let mut name = ""
  let mut until : Double? = None
  let mut at : Double? = None
  let nodes : Array[String] = []
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a == "--until" && i + 1 < args.length() {
      until = Some(parse_time(args[i + 1]))
      i += 2
    } else if a == "--at" && i + 1 < args.length() {
      at = Some(parse_time(args[i + 1]))
      i += 2
    } else if name == "" {
      name = a
      i += 1
    } else {
      nodes.push(a)
      i += 1
    }
  }
  let ex = match @MotionExamples.find(name) {
    Some(e) => e
    None => {
      println("unknown example '\{name}'. Known:")
      for e in @MotionExamples.all() {
        println("  \{e.name}")
      }
      return
    }
  }
  let until = match until {
    Some(u) => u
    None => ex.cycle
  }
  let at = match at {
    Some(t) => t
    None => 0.0
  }
  let trace = @MotionQuery.Trace::new(ex.scene, events=ex.script)
  let frame = trace.frame(at)
  let stage = trace.stage()
  let keys = if nodes.is_empty() {
    let out = []
    for n in frame.nodes {
      if n.mask_of is None && !out.contains(n.key) {
        out.push(n.key)
      }
    }
    out
  } else {
    nodes
  }
  println(
    "\{ex.name}: stage \{show_box(Some(stage))}, facts over [0, \{until}], bounds at t = \{at}",
  )
  for key in keys {
    let drawn = @MotionQuery.intervals(trace, until, @MotionQuery.drawn(key))
    let on = @MotionQuery.intervals(
      trace,
      until,
      @MotionQuery.on_stage(key, stage),
    )
    println(
      "  \{key}: \{show_box(@MotionQuery.bounds(frame, key))}; drawn \{show_spans(drawn)}; on stage \{show_spans(on)}",
    )
  }
  if keys.length() >= 2 {
    for a in 0..<keys.length() {
      for b = a + 1; b < keys.length(); b = b + 1 {
        if nodes.length() >= 2 {
          let apart = @MotionQuery.intervals(
            trace,
            until,
            @MotionQuery.apart(keys[a], keys[b]),
          )
          println("  \{keys[a]} apart from \{keys[b]}: \{show_spans(apart)}")
        }
      }
    }
  }
}
