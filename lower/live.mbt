///|
/// One native animation of a channel. A base (`hold`) fills both ways; an
/// overlay applies only inside its outermost level. `paused` freezes the
/// animation at that local time (a scrubbed timeline).
#derive(Eq, Debug)
pub(all) struct Anim {
  track : Track
  additive : Bool
  hold : Bool
  paused : Double?
}

///|
/// What a channel shows from an event on: a new model value (if any), then
/// its animations in order, a base first and overlays (additive offsets,
/// windows of fitted keyframes) after.
#derive(Eq, Debug)
pub(all) struct Op {
  node : Int32
  channel : Channel
  model : Sample?
  anims : Array[Anim]
}

///|
/// Native lowering of a scene. `plan` holds the autoplay tracks of what
/// only the autoplay timeline writes; `live` channels (written by the
/// machine, drives or one-shots) are lowered again at every event from the
/// core's description of them (`@core.Player::parts`). `replicators` become
/// `CAReplicatorLayer`s; `gradients` fill through a gradient layer.
pub struct Native {
  scene : @core.Scene
  plan : Plan
  live : Array[(Int32, Channel)]
  replicators : Array[Int32]
  gradients : Array[Int32]
  priv last : Map[(Int32, Channel), Array[(@core.Base, Array[@core.Decay])]]
}

///|
/// Channels a node of `kind` has, as `expected` lists them.
pub fn channels_of(kind : @core.Kind, gradient : Bool) -> Array[Channel] {
  let out : Array[Channel] = [
    Position,
    Anchor,
    Rotation,
    ScaleX,
    ScaleY,
    Opacity,
    Hidden,
    Bounds,
    ShadowColor,
    ShadowOpacity,
    ShadowRadius,
    ShadowOffset,
  ]
  match kind {
    Rect | Ellipse | Path =>
      out.append([
        Outline,
        if gradient {
          Gradient
        } else {
          Fill
        },
        Stroke,
        LineWidth,
        StrokeStart,
        StrokeEnd,
        Dashes,
        DashPhase,
      ])
    Text(_) => out.append([Fill, Words])
    _ => ()
  }
  out
}

///|
/// Core properties a channel shows.
pub fn channel_props(kind : @core.Kind, channel : Channel) -> Array[@core.Prop] {
  match channel {
    Position => [Position]
    Anchor => [Anchor]
    Rotation => [Rotation]
    ScaleX => [ScaleX]
    ScaleY => [ScaleY]
    Opacity => [Opacity]
    Hidden => [Visible]
    Bounds => [Size]
    Outline =>
      match kind {
        Rect => [Size, CornerRadius]
        Ellipse => [Size]
        _ => [Shape]
      }
    Fill | Gradient => [Fill]
    Stroke => [Stroke]
    LineWidth => [StrokeWidth]
    StrokeStart => [TrimStart]
    StrokeEnd => [TrimEnd]
    Dashes => [Dashes]
    DashPhase => [DashPhase]
    ShadowColor => [ShadowColor]
    ShadowOpacity => [ShadowOpacity]
    ShadowRadius => [ShadowRadius]
    ShadowOffset => [ShadowOffset]
    Words => [Content]
  }
}

///|
fn smoothed_label(scene : @core.Scene, node : Int32) -> Bool {
  scene.drives
  .iter()
  .any(d => {
    d.target is Label(n, _) &&
    n == node &&
    scene.inputs[d.input].kind is NumberIn(smooth=Some(_), ..)
  })
}

///|
pub fn Native::new(scene : @core.Scene) -> Native {
  let (lowered, replicators) = lower_static(scene, true)
  let gradients = gradient_nodes(scene)
  let dynamic = scene.dynamic_slots()
  let copies = @set.Set([])
  for id, node in scene.nodes {
    if node.kind is Replicator(_) && !replicators.contains(id) {
      for c in subtree(scene, id) {
        copies.insert(c)
      }
    }
  }
  let live = []
  let sampled = lowered.sampled.copy()
  for id, node in scene.nodes {
    if copies.contains(id) {
      continue
    }
    let written_by = (p : @core.Prop) => dynamic.contains(@core.slot(id, p))
    let pose = written_by(Rotation) || written_by(ScaleX) || written_by(ScaleY)
    for channel in channels_of(node.kind, gradients.contains(id)) {
      let written = channel_props(node.kind, channel).iter().any(written_by) ||
        (pose && channel is (Rotation | ScaleX | ScaleY))
      if !written {
        continue
      }
      if channel is Words && smoothed_label(scene, id) {
        sampled.push("\{node.name}.content: smoothed label text")
        continue
      }
      live.push((id, channel))
    }
  }
  {
    scene,
    plan: { tracks: lowered.tracks, sampled, },
    live,
    replicators,
    gradients,
    last: Map([]),
  }
}

///|
/// Whether `channel` of `node` is animated natively (by the plan or live).
pub fn Native::owns(self : Native, node : Int32, channel : Channel) -> Bool {
  self.live.contains((node, channel)) ||
  self.plan.tracks.iter().any(t => t.node == node && t.channel == channel)
}

///|
/// The channel's sample at `t` as the core shows it (untinted).
fn channel_at(
  player : @core.Player,
  node : Int32,
  kind : @core.Kind,
  channel : Channel,
  t : Double,
) -> Sample {
  match (channel, kind) {
    (Outline, Rect) => {
      let (w, h) = player.value(node, Size, t).vec()
      let r = player.value(node, CornerRadius, t).num()
      Shape(RoundRect(w, h, @core.clamp_radius(w, h, r)))
    }
    (Outline, Ellipse) => {
      let (w, h) = player.value(node, Size, t).vec()
      Shape(Oval(w, h))
    }
    _ =>
      sample_of(channel, player.value(node, channel_props(kind, channel)[0], t))
  }
}

///|
fn biggest(xs : Array[Double]) -> Double {
  xs.fold(init=0.0, (m, x) => if x.abs() > m { x.abs() } else { m })
}

///|
fn span_track(
  node : Int32,
  channel : Channel,
  begin : Double,
  length : Double,
  times : Array[Double],
  values : Array[Sample],
  timings : Array[Timing],
) -> Track {
  {
    node,
    channel,
    levels: [Span(begin, length)],
    discrete: false,
    times: times.map(x => (x - begin) / length),
    values,
    timings,
  }
}

///|
/// Additive animations of a blend offset decaying to zero: a tween is one
/// segment shaped by the blend's ease; a spring is the sum of its two
/// closed-form modes (released from the offset, and from the velocity),
/// each fitted.
fn decay_anims(node : Int32, channel : Channel, d : @core.Decay) -> Array[Anim] {
  let sample = (comps : Array[Double]) => {
    sample_of(channel, d.template.with_components(comps))
  }
  let zero = d.delta.map(_ => 0.0)
  let overlay = (track : Track) => {
    track: subdivide(track),
    additive: true,
    hold: false,
    paused: None,
  }
  match d.blend.ease {
    Spring(spring) => {
      let out = []
      let tol = tolerance(channel)
      for mode in [(d.delta, 1.0, 0.0), (d.velocity, 0.0, 1.0)] {
        let (vector, x0, v0) = mode
        let size = biggest(sample(vector).components())
        if size <= 0.0 {
          continue
        }
        let length = spring_tail(spring, x0, v0, 0.1 * tol / size)
        let (ts, gs, timings) = fit(
          s => [spring.motion(x0, v0, s - d.at).0],
          d.at,
          d.at + length,
          0.5 * tol / size,
        )
        out.push(
          overlay(
            span_track(
              node,
              channel,
              d.at,
              length,
              ts,
              gs.map(g => sample(vector.map(x => x * g[0]))),
              timings,
            ),
          ),
        )
      }
      out
    }
    ease => {
      let length = if d.blend.duration > 0.0 {
        d.blend.duration
      } else {
        1.0e-6
      }
      let (values, timing) = match (ease, ease.bezier()) {
        (_, Some((x1, y1, x2, y2))) =>
          ([sample(d.delta), sample(zero)], Timing::Cubic(x1, y1, x2, y2))
        (Hold, _) => ([sample(d.delta), sample(d.delta)], Linear)
        _ => ([sample(d.delta), sample(zero)], Linear)
      }
      [
        overlay({
          node,
          channel,
          levels: [Span(d.at, length)],
          discrete: false,
          times: [0.0, 1.0],
          values,
          timings: [timing],
        }),
      ]
    }
  }
}

///|
/// Seconds a decay lasts before it is within tolerance of zero.
fn decay_length(channel : Channel, d : @core.Decay) -> Double {
  match d.blend.ease {
    Spring(spring) => {
      let eps = 0.1 * tolerance(channel)
      let a = biggest(d.delta)
      let b = biggest(d.velocity)
      let la = if a > 0.0 {
        spring_tail(spring, 1.0, 0.0, eps / a)
      } else {
        0.0
      }
      let lb = if b > 0.0 {
        spring_tail(spring, 0.0, 1.0, eps / b)
      } else {
        0.0
      }
      @cmp.maximum(la, lb)
    }
    _ => d.blend.duration
  }
}

///|
/// The channel over `[t0, t1]` as fitted keyframes (a window overlay).
fn bake(
  player : @core.Player,
  node : Int32,
  kind : @core.Kind,
  channel : Channel,
  t0 : Double,
  t1 : Double,
) -> Track {
  let template = channel_at(player, node, kind, channel, t0)
  let n = template.components().length()
  let f = (t : Double) => {
    let c = channel_at(player, node, kind, channel, t).components()
    if c.length() == n {
      c
    } else {
      template.components()
    }
  }
  let (ts, vs, timings) = fit(f, t0, t1, tolerance(channel))
  subdivide(
    span_track(
      node,
      channel,
      t0,
      t1 - t0,
      ts,
      vs.map(v => template.with_components(v)),
      timings,
    ),
  )
}

///|
fn base_anim(track : Track) -> Anim {
  { track: subdivide(track), additive: false, hold: true, paused: None, }
}

///|
/// When a drive's smoothing has settled to within tolerance.
fn settle_time(
  player : @core.Player,
  node : Int32,
  kind : @core.Kind,
  channel : Channel,
  since : Double,
  blend : @core.Blend,
) -> Double {
  let final_ = channel_at(player, node, kind, channel, since + 600.0)
  let mut w = since + blend.length()
  while w < since + 30.0 &&
        spread(channel_at(player, node, kind, channel, w), final_) >
        0.1 * tolerance(channel) {
    w += 0.05
  }
  w
}

///|
fn Native::lower(
  self : Native,
  player : @core.Player,
  id : Int32,
  channel : Channel,
  parts : Array[(@core.Base, Array[@core.Decay])],
  t : Double,
) -> Op {
  let kind = self.scene.nodes[id].kind
  let props = channel_props(kind, channel)
  let additive = channel
    is (Position
    | Anchor
    | Rotation
    | ScaleX
    | ScaleY
    | Opacity
    | Bounds
    | LineWidth
    | StrokeStart
    | StrokeEnd
    | DashPhase
    | ShadowOpacity
    | ShadowRadius
    | ShadowOffset)
  let anims = []
  let mut model = channel_at(player, id, kind, channel, t)
  let mut window = t
  let mut settled : Sample? = None
  let until = (timeline : @core.Timeline, origin : Double) => {
    @cmp.minimum(origin + timeline.duration, t + 30.0)
  }
  let sources = props.mapi((i, p) => {
    match parts[i].0 {
      Still(v) => Source::Fixed(v)
      Timed(timeline, origin, start) => timed(timeline, id, p, origin, start)
      Driven(_, _) => Sampled("drive")
    }
  })
  let boxed = channel is Outline && kind is (Rect | Ellipse)
  if !boxed {
    let prop = props[0]
    match (parts[0].0, sources[0]) {
      (_, Fixed(v)) => {
        model = sample_of(channel, v)
        settled = Some(model)
      }
      (Timed(timeline, origin, _), Animated(curves)) =>
        match tracks_of(id, channel, curves) {
          Ok(tracks) => anims.append(tracks.map(base_anim))
          Err(_) => window = @cmp.maximum(window, until(timeline, origin))
        }
      (Timed(timeline, origin, _), _) =>
        window = @cmp.maximum(window, until(timeline, origin))
      (Driven(i, since), _) => {
        let drive = self.scene.drives[i]
        let input = self.scene.inputs[drive.input]
        match input.kind {
          NumberIn(smooth=Some(blend), ..) => {
            let w = settle_time(player, id, kind, channel, since, blend)
            window = @cmp.maximum(window, w)
            settled = Some(channel_at(player, id, kind, channel, w))
          }
          NumberIn(min~, max~, ..) if drive.target is Scrub(timeline) => {
            let x = if max == min {
              0.0
            } else {
              (player.smoothed(drive.input, t) - min) / (max - min)
            }
            let base = self.scene.nodes[id].base_value(prop)
            let starts = timeline.tracks
              .iter()
              .any(tr => {
                tr.node == id &&
                tr.prop == prop &&
                tr.keys.iter().any(k => k.value is Start)
              })
            match (starts, timed(timeline, id, prop, 0.0, base)) {
              (false, Animated(curves)) =>
                if tracks_of(id, channel, curves) is Ok(tracks) {
                  for track in tracks {
                    anims.push({
                      track: subdivide(track),
                      additive: false,
                      hold: true,
                      paused: Some(x * timeline.duration),
                    })
                  }
                }
              _ => ()
            }
          }
          _ => ()
        }
      }
      _ => ()
    }
    for d in parts[0].1 {
      match d.hold {
        Some(h) =>
          anims.push({
            track: {
              node: id,
              channel,
              levels: [Span(d.at, @cmp.maximum(d.until - d.at, 1.0e-6))],
              discrete: true,
              times: [0.0, 0.5, 1.0],
              values: [sample_of(channel, h), sample_of(channel, h)],
              timings: [],
            },
            additive: false,
            hold: false,
            paused: None,
          })
        None if additive => anims.append(decay_anims(id, channel, d))
        None => window = @cmp.maximum(window, d.at + decay_length(channel, d))
      }
    }
  } else {
    // A rect or ellipse outline from its size (and corner radius).
    let rect = kind is Rect
    let radius = if rect { sources[1] } else { Fixed(Num(0.0)) }
    for i, p in parts {
      for d in p.1 {
        window = @cmp.maximum(window, d.at + decay_length(channel, d))
      }
      match p.0 {
        Timed(timeline, origin, _) =>
          if !(sources[i] is Animated(_)) {
            window = @cmp.maximum(window, until(timeline, origin))
          }
        Driven(_, _) => window = @cmp.maximum(window, t + 30.0)
        Still(_) => ()
      }
    }
    let outline = (w : Double, h : Double, r : Double) => {
      Sample::Shape(
        if rect {
          RoundRect(w, h, @core.clamp_radius(w, h, r))
        } else {
          Oval(w, h)
        },
      )
    }
    match (sources[0], radius) {
      (Fixed(s), Fixed(r)) => {
        model = outline(s.vec().0, s.vec().1, r.num())
        settled = Some(model)
      }
      (Animated([c]), Fixed(r)) => {
        let r = r.num()
        anims.push(
          base_anim(
            outline_track(
              id,
              rect,
              c.levels,
              c.times,
              c.values.map(v => (v.vec().0, v.vec().1, r)),
              c.timings,
              [],
            ),
          ),
        )
      }
      (Fixed(s), Animated([c])) if rect => {
        let (w, h) = s.vec()
        anims.push(
          base_anim(
            outline_track(
              id,
              rect,
              c.levels,
              c.times,
              c.values.map(v => (w, h, v.num())),
              c.timings,
              [],
            ),
          ),
        )
      }
      (Animated([sc]), Animated([rc])) if rect && same_timing(sc, rc) =>
        anims.push(
          base_anim(
            outline_track(
              id,
              rect,
              sc.levels,
              sc.times,
              sc.values.mapi((i, v) => {
                (v.vec().0, v.vec().1, rc.values[i].num())
              }),
              sc.timings,
              [],
            ),
          ),
        )
      _ => {
        window = @cmp.maximum(window, t + 30.0)
        settled = None
      }
    }
  }
  if window > t {
    anims.push({
      track: bake(player, id, kind, channel, t, window),
      additive: false,
      hold: false,
      paused: None,
    })
    if anims.length() == 1 {
      model = match settled {
        Some(s) => s
        None => channel_at(player, id, kind, channel, window)
      }
    }
  }
  { node: id, channel, model: Some(model), anims, }
}

///|
/// Ops for every live channel whose make-up changed at `t`. Call after
/// `player` has taken the events at `t` (and at time 0 for the first
/// state); valid until the next event or exit-time pass.
pub fn Native::react(
  self : Native,
  player : @core.Player,
  t : Double,
) -> Array[Op] {
  let ops = []
  for entry in self.live {
    let (id, channel) = entry
    let kind = self.scene.nodes[id].kind
    let parts = channel_props(kind, channel).map(p => player.parts(id, p, t))
    if self.last.get(entry) is Some(before) && before == parts {
      continue
    }
    self.last[entry] = parts
    ops.push(self.lower(player, id, channel, parts, t))
  }
  ops
}

///|
/// Forgets what was lowered (after the stage dropped its animations).
pub fn Native::reset(self : Native) -> Unit {
  self.last.clear()
}
