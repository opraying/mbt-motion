///|
/// Pure zero-FFI UI host transition lowering (`opraying/motion/MotionUi`).
/// Bridges instant-final-model UI commits onto out-of-process compositor
/// backends (Core Animation on macOS/iOS, Web Animations API on Web) with zero
/// main-thread per-frame stepping.

///|
/// How a UI property animation combines with the layer's instant final model value.
#derive(Eq, Debug)
pub(all) enum Mode {
  /// Absolute replacement animation from `from` (or current presentation value) to `to`.
  FromPresentation
  /// Additive residual animation (`from - to` -> `0`), allowing concurrent layout/FLIP
  /// impulses to sum smoothly on the compositor without cancelling prior impulses.
  Residual
}

///|
/// One UI channel transition emitted after the host has already written the
/// final target value onto the underlying view/layer model.
#derive(Eq, Debug)
pub(all) struct Change {
  channel : @MotionLower.Channel
  mode : Mode
  from : @MotionLower.Sample
  to : @MotionLower.Sample
  curve : @MotionCurve.Curve
}

///|
/// Construct a `Change` descriptor for `channel`.
pub fn Change::new(
  channel : @MotionLower.Channel,
  from~ : @MotionLower.Sample,
  to~ : @MotionLower.Sample,
  curve~ : @MotionCurve.Curve,
  mode~ : Mode = FromPresentation,
) -> Change {
  { channel, mode, from, to, curve }
}

///|
/// Compositor-ready animation instruction produced by `lower_change`.
#derive(Eq, Debug)
pub(all) enum LoweredAnim {
  /// Two-point `CABasicAnimation` / WAAPI tween with a single timing segment.
  Basic(
    channel~ : @MotionLower.Channel,
    additive~ : Bool,
    from~ : @MotionLower.Sample,
    to~ : @MotionLower.Sample,
    duration~ : Double,
    delay~ : Double,
    timing~ : @MotionLower.Timing
  )
  /// Native `CASpringAnimation` — strictly emitted ONLY when `zeta <= 1.0`,
  /// `play_in is None`, and `velocity == 0.0` (Spike 1 invariant: Core Animation
  /// clamps `zeta > 1` overdamped springs to critical damping with up to 55% error).
  Spring(
    channel~ : @MotionLower.Channel,
    additive~ : Bool,
    from~ : @MotionLower.Sample,
    to~ : @MotionLower.Sample,
    stiffness~ : Double,
    damping~ : Double,
    mass~ : Double,
    duration~ : Double,
    delay~ : Double
  )
  /// Adaptive Hermite-fitted & subdivided `CAKeyframeAnimation` (`@MotionLower.Track`)
  /// with normalized `[0.0, 1.0]` key times, used for overdamped springs,
  /// `play_in` time-compressed springs (`soft` / `pop`), initial velocity, and
  /// non-cubic easings.
  Keyframes(
    track~ : @MotionLower.Track,
    additive~ : Bool,
    duration~ : Double,
    delay~ : Double
  )
}

///|
/// Duration in seconds of the active motion portion of `self`.
pub fn LoweredAnim::duration(self : LoweredAnim) -> Double {
  match self {
    Basic(duration~, ..) | Spring(duration~, ..) | Keyframes(duration~, ..) =>
      duration
  }
}

///|
/// Initial delay in seconds before `self` starts moving.
pub fn LoweredAnim::delay(self : LoweredAnim) -> Double {
  match self {
    Basic(delay~, ..) | Spring(delay~, ..) | Keyframes(delay~, ..) => delay
  }
}

///|
/// Object-safe compositor backend contract for UI node transitions.
pub(open) trait Backend {
  /// Apply one or more property transitions onto `node`.
  apply(Self, Int32, ArrayView[Change]) -> Unit
  /// Play `changes` as an exit transition on `node`, invoking `finalize` idempotently
  /// once the compositor finishes (or immediately if `node` cannot be retired).
  /// Returns `true` when the backend took ownership of delayed retirement.
  retire(Self, Int32, ArrayView[Change], () -> Unit) -> Bool
  /// Read `node`'s in-flight presentation frame `(x, y, w, h)` in parent coordinates,
  /// if `node` is known to the backend.
  presentation_rect(Self, Int32) -> (Double, Double, Double, Double)?
  /// Cancel all active animations and pending retire callbacks for `node`.
  cancel(Self, Int32) -> Unit
}

///|
/// Build a 2D affine matrix pivoting scale `(sx, sy)` and clockwise rotation
/// `rotate_deg` around `(width / 2, height / 2)`, plus translation `(tx, ty)`,
/// without mutating `CALayer.anchorPoint = (0, 0)`.
pub fn centered_affine(
  width : Double,
  height : Double,
  tx~ : Double = 0.0,
  ty~ : Double = 0.0,
  sx~ : Double = 1.0,
  sy~ : Double = 1.0,
  rotate_deg~ : Double = 0.0,
) -> @MotionCore.Matrix {
  let cx = width * 0.5
  let cy = height * 0.5
  let rad = rotate_deg * (@math.PI / 180.0)
  let cos_r = if rotate_deg == 0.0 { 1.0 } else { @math.cos(rad) }
  let sin_r = if rotate_deg == 0.0 { 0.0 } else { @math.sin(rad) }
  let a = sx * cos_r
  let b = sx * sin_r
  let c = -sy * sin_r
  let d = sy * cos_r
  {
    a,
    b,
    c,
    d,
    e: cx + tx - cx * a - cy * c,
    f: cy + ty - cx * b - cy * d,
  }
}

///|
/// Compute the additive residual `(from - to, zero)` pair for a sample, or
/// `None` if the sample kind does not support additive composition.
pub fn residual_endpoints(
  from : @MotionLower.Sample,
  to : @MotionLower.Sample,
) -> (@MotionLower.Sample, @MotionLower.Sample)? {
  match (from, to) {
    (Scalar(a), Scalar(b)) => Some((Scalar(a - b), Scalar(0.0)))
    (Point(x0, y0), Point(x1, y1)) =>
      Some((Point(x0 - x1, y0 - y1), Point(0.0, 0.0)))
    _ => None
  }
}

///|
/// Return `true` when `spring` is safe to dispatch directly to `CASpringAnimation`:
/// `zeta <= 1.0`, `play_in is None`, and `velocity == 0.0`.
pub fn can_use_native_ca_spring(
  spring : @MotionCore.Spring,
  play_in : Double?,
) -> Bool {
  if play_in is Some(_) {
    return false
  }
  if spring.velocity.abs() > 1.0e-9 {
    return false
  }
  if !(spring.stiffness > 0.0) || !(spring.mass > 0.0) || spring.damping < 0.0 {
    return false
  }
  let zeta = spring.damping / (2.0 * (spring.stiffness * spring.mass).sqrt())
  zeta <= 1.0 + 1.0e-9
}

///|
fn fit_curve_keyframes(
  channel : @MotionLower.Channel,
  start_sample : @MotionLower.Sample,
  end_sample : @MotionLower.Sample,
  duration : Double,
  delay : Double,
  progress_at : (Double) -> Double,
) -> @MotionLower.Track {
  let c0 = start_sample.components()
  let c1 = end_sample.components()
  let n = c0.length()
  let eval = fn(u : Double) -> Array[Double] {
    let p = if u <= 0.0 {
      0.0
    } else if u >= 1.0 {
      1.0
    } else {
      progress_at(u)
    }
    Array::makei(n, fn(i) { c0[i] + (c1[i] - c0[i]) * p })
  }
  let tol = @MotionLower.tolerance(channel)
  let (times, raw_vals, timings) = @MotionLower.fit(eval, 0.0, 1.0, tol)
  let values = raw_vals.map(fn(cs) { start_sample.with_components(cs) })
  // Snap exact start and landing samples to eliminate boundary drift.
  if !values.is_empty() {
    values[0] = start_sample
    values[values.length() - 1] = end_sample
  }
  let raw_track : @MotionLower.Track = {
    node: 0,
    channel,
    levels: [Span(delay, duration)],
    discrete: false,
    times,
    values,
    timings,
  }
  @MotionLower.subdivide(raw_track)
}

///|
/// Lower a `Change` into a compositor `LoweredAnim`, or `None` when the curve
/// is `Instant`, zero-duration, or `from == to`.
pub fn lower_change(change : Change) -> LoweredAnim? {
  if change.from == change.to || change.curve.is_instant() {
    return None
  }
  let duration = change.curve.duration()
  let delay = change.curve.delay()
  if !(duration > 0.0) {
    return None
  }
  let (additive, start_sample, end_sample) = match change.mode {
    Residual =>
      match residual_endpoints(change.from, change.to) {
        Some((res_from, res_to)) => (true, res_from, res_to)
        None => (false, change.from, change.to)
      }
    FromPresentation => (false, change.from, change.to)
  }
  if start_sample == end_sample {
    return None
  }
  match change.curve {
    Instant => None
    Timing(ease~, ..) =>
      match ease {
        Hold => None
        Linear =>
          Some(
            Basic(
              channel=change.channel,
              additive~,
              from=start_sample,
              to=end_sample,
              duration~,
              delay~,
              timing=Linear,
            ),
          )
        Spring(sp) => {
          let natural = sp.settling()
          let track = fit_curve_keyframes(
            change.channel,
            start_sample,
            end_sample,
            duration,
            delay,
            fn(u) { sp.progress(u * natural) },
          )
          Some(Keyframes(track~, additive~, duration~, delay~))
        }
        other =>
          match other.bezier() {
            Some((x1, y1, x2, y2)) =>
              Some(
                Basic(
                  channel=change.channel,
                  additive~,
                  from=start_sample,
                  to=end_sample,
                  duration~,
                  delay~,
                  timing=Cubic(x1, y1, x2, y2),
                ),
              )
            None => {
              let track = fit_curve_keyframes(
                change.channel,
                start_sample,
                end_sample,
                duration,
                delay,
                fn(u) { other.at(u, duration~) },
              )
              Some(Keyframes(track~, additive~, duration~, delay~))
            }
          }
      }
    Spring(spring~, play_in~, ..) =>
      if can_use_native_ca_spring(spring, play_in) {
        let m = if spring.mass > 0.0 { spring.mass } else { 1.0 }
        let settle_dur = @MotionCurve.settle(spring)
        Some(
          Spring(
            channel=change.channel,
            additive~,
            from=start_sample,
            to=end_sample,
            stiffness=spring.stiffness,
            damping=spring.damping,
            mass=m,
            duration=settle_dur,
            delay~,
          ),
        )
      } else {
        let natural = if spring.velocity.abs() > 1.0e-9 {
          spring.settling()
        } else {
          @MotionCurve.settle(spring)
        }
        let eff_dur = match play_in {
          Some(d) => d
          None => natural
        }
        if !(eff_dur > 0.0) {
          return None
        }
        let scale = if play_in is Some(_) { natural } else { eff_dur }
        let track = fit_curve_keyframes(
          change.channel,
          start_sample,
          end_sample,
          eff_dur,
          delay,
          fn(u) { spring.progress(u * scale) },
        )
        Some(Keyframes(track~, additive~, duration=eff_dur, delay~))
      }
  }
}
