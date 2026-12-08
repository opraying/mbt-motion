///|
/// Cross-platform zero-FFI zero-layout batch `SamplerBackend` (`opraying/motion/MotionUi`).
/// Provides exact `@MotionCurve.Curve::progress` parity with `CABackend` and `WaapiBackend`
/// for Linux GTK4, Windows/Android fallback paths, and headless tests on `native+js`.

///|
/// One merged property sample emitted by `SamplerBackend::step(dt)` for a
/// single `(node, channel)` pair (ready for zero-layout visual-only host writes).
#derive(Eq, Debug)
pub(all) struct SampledUpdate {
  node : Int32
  channel : @MotionLower.Channel
  value : @MotionLower.Sample
}

///|
priv struct AbsoluteTrack {
  from : @MotionLower.Sample
  to : @MotionLower.Sample
  curve : @MotionCurve.Curve
  mut elapsed : Double
}

///|
priv struct ResidualTrack {
  delta : @MotionLower.Sample
  zero : @MotionLower.Sample
  curve : @MotionCurve.Curve
  mut elapsed : Double
}

///|
priv struct ChannelState {
  mut target : @MotionLower.Sample
  mut absolute : AbsoluteTrack?
  residuals : Array[ResidualTrack]
}

///|
priv struct PendingSamplerRetire {
  fired : Ref[Bool]
  finalize : () -> Unit
}

///|
/// Pure zero-FFI batch sampler backend implementing `@MotionUi.Backend`.
pub struct SamplerBackend {
  priv channels : Map[(Int32, @MotionLower.Channel), ChannelState]
  priv models : Map[(Int32, @MotionLower.Channel), @MotionLower.Sample]
  priv retires : Map[Int32, PendingSamplerRetire]
}

///|
/// Construct an empty `SamplerBackend`.
pub fn SamplerBackend::new() -> SamplerBackend {
  { channels: Map([]), models: Map([]), retires: Map([]), }
}

///|
fn lerp_sample(
  from : @MotionLower.Sample,
  to : @MotionLower.Sample,
  p : Double,
) -> @MotionLower.Sample {
  if p == 0.0 {
    return from
  }
  if p == 1.0 {
    return to
  }
  let c0 = from.components()
  let c1 = to.components()
  let n = c0.length()
  if n == 0 || n != c1.length() {
    return if p >= 1.0 { to } else { from }
  }
  from.with_components(Array::makei(n, fn(i) { c0[i] + (c1[i] - c0[i]) * p }))
}

///|
fn add_sample(
  base : @MotionLower.Sample,
  delta : @MotionLower.Sample,
) -> @MotionLower.Sample {
  match (base, delta) {
    (Scalar(a), Scalar(b)) => Scalar(a + b)
    (Point(x0, y0), Point(x1, y1)) => Point(x0 + x1, y0 + y1)
    _ => base
  }
}

///|
fn ChannelState::is_active(self : ChannelState) -> Bool {
  self.absolute is Some(_) || !self.residuals.is_empty()
}

///|
fn ChannelState::sample(self : ChannelState) -> @MotionLower.Sample {
  let mut val = match self.absolute {
    Some(abs) => {
      let p = if abs.elapsed >= abs.curve.total() {
        1.0
      } else {
        abs.curve.progress(abs.elapsed)
      }
      lerp_sample(abs.from, abs.to, p)
    }
    None => self.target
  }
  for res in self.residuals {
    let p = if res.elapsed >= res.curve.total() {
      1.0
    } else {
      res.curve.progress(res.elapsed)
    }
    let rem = lerp_sample(res.delta, res.zero, p)
    val = add_sample(val, rem)
  }
  val
}

///|
fn SamplerBackend::apply_one(
  self : SamplerBackend,
  node : Int32,
  change : Change,
) -> Bool {
  let key = (node, change.channel)
  self.models[key] = change.to
  if change.from == change.to ||
    change.curve.is_instant() ||
    !(change.curve.duration() > 0.0) {
    if self.channels.get(key) is Some(st) {
      st.target = change.to
    }
    return false
  }
  let st = match self.channels.get(key) {
    Some(existing) => existing
    None => { target: change.to, absolute: None, residuals: [], }
  }
  let was_active = st.is_active()
  let cur_sample = if was_active { st.sample() } else { change.from }
  st.target = change.to
  match change.mode {
    Residual =>
      match residual_endpoints(change.from, change.to) {
        Some((delta, zero)) =>
          // Spike 2 parity: fold > 2 stacked additive residuals into 1 FromPresentation
          // track starting seamlessly from the current sampled value.
          if st.residuals.length() >= 2 {
            st.residuals.clear()
            st.absolute = Some({
              from: cur_sample,
              to: change.to,
              curve: change.curve,
              elapsed: 0.0,
            })
          } else {
            st.residuals.push({
              delta,
              zero,
              curve: change.curve,
              elapsed: 0.0,
            })
          }
        None => {
          st.residuals.clear()
          st.absolute = Some({
            from: cur_sample,
            to: change.to,
            curve: change.curve,
            elapsed: 0.0,
          })
        }
      }
    FromPresentation => {
      st.residuals.clear()
      st.absolute = Some({
        from: cur_sample,
        to: change.to,
        curve: change.curve,
        elapsed: 0.0,
      })
    }
  }
  self.channels[key] = st
  true
}

///|
/// Return `true` while at least one channel track is still animating.
pub fn SamplerBackend::has_active(self : SamplerBackend) -> Bool {
  !self.channels.is_empty()
}

///|
/// Return the number of active `(node, channel)` tracks currently animating.
pub fn SamplerBackend::active_count(self : SamplerBackend) -> Int32 {
  self.channels.length().to_int()
}

///|
/// Return the number of active additive residual tracks on `(node, channel)`.
pub fn SamplerBackend::active_residual_count(
  self : SamplerBackend,
  node : Int32,
  channel : @MotionLower.Channel,
) -> Int32 {
  match self.channels.get((node, channel)) {
    Some(st) => st.residuals.length().to_int()
    None => 0
  }
}

///|
/// Advance all active tracks by `dt` seconds and return exactly one merged
/// `SampledUpdate` per active `(node, channel)`. Settled tracks emit their
/// final landing value and are removed; completed `retire` nodes invoke their
/// `finalize` callback idempotently.
pub fn SamplerBackend::step(
  self : SamplerBackend,
  dt : Double,
) -> Array[SampledUpdate] {
  let step_dt = if dt > 0.0 { dt } else { 0.0 }
  let updates : Array[SampledUpdate] = []
  let finished_keys : Array[(Int32, @MotionLower.Channel)] = []
  for key, st in self.channels {
    let (node, channel) = key
    if st.absolute is Some(abs) {
      abs.elapsed = abs.elapsed + step_dt
    }
    for res in st.residuals {
      res.elapsed = res.elapsed + step_dt
    }
    let val = st.sample()
    updates.push({ node, channel, value: val, })
    if st.absolute is Some(abs) && abs.elapsed >= abs.curve.total() {
      st.absolute = None
    }
    let kept : Array[ResidualTrack] = []
    for res in st.residuals {
      if res.elapsed < res.curve.total() {
        kept.push(res)
      }
    }
    st.residuals.clear()
    for r in kept {
      st.residuals.push(r)
    }
    if !st.is_active() {
      finished_keys.push(key)
    }
  }
  for key in finished_keys {
    self.channels.remove(key)
  }
  if !self.retires.is_empty() {
    let settled_nodes : Array[Int32] = []
    for node, _ in self.retires {
      let mut still_running = false
      for key, _ in self.channels {
        if key.0 == node {
          still_running = true
          break
        }
      }
      if !still_running {
        settled_nodes.push(node)
      }
    }
    for node in settled_nodes {
      if self.retires.get(node) is Some(entry) {
        self.retires.remove(node)
        self.clear_node_models(node)
        if !entry.fired.val {
          entry.fired.val = true
          (entry.finalize)()
        }
      }
    }
  }
  updates
}

///|
fn SamplerBackend::clear_node_models(
  self : SamplerBackend,
  node : Int32,
) -> Unit {
  let stale : Array[(Int32, @MotionLower.Channel)] = []
  for key, _ in self.models {
    if key.0 == node {
      stale.push(key)
    }
  }
  for key in stale {
    self.models.remove(key)
  }
}

///|
/// Apply one or more property transitions onto `node`.
pub fn SamplerBackend::apply(
  self : SamplerBackend,
  node : Int32,
  changes : ArrayView[Change],
) -> Unit {
  for ch in changes {
    ignore(self.apply_one(node, ch))
  }
}

///|
pub impl Backend for SamplerBackend with fn apply(self, node, changes) {
  self.apply(node, changes)
}

///|
/// Play `changes` as an exit transition on `node`, invoking `finalize` idempotently
/// once all exit tracks settle in `step(dt)` (or synchronously if no exit track
/// can be started, returning `false`).
pub fn SamplerBackend::retire(
  self : SamplerBackend,
  node : Int32,
  changes : ArrayView[Change],
  finalize : () -> Unit,
) -> Bool {
  let mut started = false
  for ch in changes {
    if self.apply_one(node, ch) {
      started = true
    }
  }
  if !started {
    finalize()
    return false
  }
  self.retires[node] = { fired: { val: false, }, finalize, }
  true
}

///|
pub impl Backend for SamplerBackend with fn retire(
  self,
  node,
  changes,
  finalize,
) {
  self.retire(node, changes, finalize)
}

///|
fn SamplerBackend::current_point(
  self : SamplerBackend,
  node : Int32,
  channel : @MotionLower.Channel,
) -> (Double, Double)? {
  let sample = match self.channels.get((node, channel)) {
    Some(st) => Some(st.sample())
    None => self.models.get((node, channel))
  }
  match sample {
    Some(Point(a, b)) => Some((a, b))
    _ => None
  }
}

///|
/// Read `node`'s in-flight presentation rect `(x, y, w, h)` from active `Position`
/// and `Bounds` tracks (falling back to latest recorded model geometry).
pub fn SamplerBackend::presentation_rect(
  self : SamplerBackend,
  node : Int32,
) -> (Double, Double, Double, Double)? {
  let pos = self.current_point(node, Position)
  let sz = self.current_point(node, Bounds)
  match (pos, sz) {
    (None, None) => None
    _ => {
      let (x, y) = pos.unwrap_or((0.0, 0.0))
      let (w, h) = sz.unwrap_or((0.0, 0.0))
      Some((x, y, w, h))
    }
  }
}

///|
pub impl Backend for SamplerBackend with fn presentation_rect(self, node) {
  self.presentation_rect(node)
}

///|
/// Cancel all active tracks and pending retire state for `node`.
pub fn SamplerBackend::cancel(self : SamplerBackend, node : Int32) -> Unit {
  if self.retires.get(node) is Some(entry) {
    entry.fired.val = true
    self.retires.remove(node)
  }
  let stale : Array[(Int32, @MotionLower.Channel)] = []
  for key, _ in self.channels {
    if key.0 == node {
      stale.push(key)
    }
  }
  for key in stale {
    self.channels.remove(key)
  }
}

///|
pub impl Backend for SamplerBackend with fn cancel(self, node) {
  self.cancel(node)
}
