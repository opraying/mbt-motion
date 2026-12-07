///|
/// Browser DOM UI Motion compositor bridge (`DomMotion`) implementing
/// `@UiNativeReconciler.MotionOps[Int32]` over `@MotionWaapi.WaapiBackend`
/// (`opraying/motion-ui-native/MotionUiDom`, `js` target, zero raw `extern "js"`).
///
/// Mount via `@UiNativeDom.mount(doc, container, app, props, setup=fn(s) {
///   ignore(@MotionUiDom.DomMotion::attach(s))
/// })`.

///|
/// Telemetry counters recorded by `DomMotion`.
#derive(Eq, Debug)
pub(all) struct DomMotionStats {
  frame_anims : Int32
  visual_anims : Int32
  enter_anims : Int32
  retire_anims : Int32
}

///|
pub impl Show for DomMotionStats with output(self, logger) {
  logger.write_string(
    "DomMotionStats(frame=\{self.frame_anims}, visual=\{self.visual_anims}, enter=\{self.enter_anims}, retire=\{self.retire_anims})",
  )
}

///|
/// Live Web Animations API `MotionOps[Int32]` bridge bound to a `DomNativeSurface`.
pub struct DomMotion {
  backend : @MotionWaapi.WaapiBackend
  priv resolve_element : (Int32, @MotionLower.Channel) -> @Dom.Element?
  priv resolve_frame : ((Int32) -> @Taffy.Rect?)?
  priv mut frame_anims : Int32
  priv mut visual_anims : Int32
  priv mut enter_anims : Int32
  priv mut retire_anims : Int32
}

///|
/// Construct a `DomMotion` with a custom element resolver (useful for headless
/// tests and custom DOM containers).
pub fn DomMotion::new(
  resolve_element : (Int32, @MotionLower.Channel) -> @Dom.Element?,
  resolve_frame? : (Int32) -> @Taffy.Rect?,
) -> DomMotion {
  let resolve_rect = match resolve_frame {
    Some(f) =>
      Some(fn(id) {
        match f(id) {
          Some(r) => Some((r.x, r.y, r.w, r.h))
          None => None
        }
      })
    None => None
  }
  let backend = match resolve_rect {
    Some(rf) => @MotionWaapi.WaapiBackend::new(resolve_element, resolve_rect=rf)
    None => @MotionWaapi.WaapiBackend::new(resolve_element)
  }
  {
    backend,
    resolve_element,
    resolve_frame,
    frame_anims: 0,
    visual_anims: 0,
    enter_anims: 0,
    retire_anims: 0,
  }
}

///|
/// Set the WAAPI playback rate multiplier (e.g. `0.35` for Slow-Mo inspection)
/// for all active and future animations driven by `self`.
pub fn DomMotion::set_playback_rate(self : DomMotion, rate : Double) -> Unit {
  self.backend.set_playback_rate(rate)
}

///|
/// Read the current WAAPI playback rate multiplier on `self`.
pub fn DomMotion::playback_rate(self : DomMotion) -> Double {
  self.backend.playback_rate()
}

///|
/// Detach a retiring DOM element from normal Flexbox flow by locking it at its
/// current viewport rect (`position: fixed`), so siblings can immediately reflow
/// and FLIP into the vacated space while the exit animation plays out.
/// Safe no-op in headless Node/Bun environments where DOM geometry is absent.
fn DomMotion::lock_retiring_element(self : DomMotion, node_id : Int32) -> Unit {
  guard (self.resolve_element)(node_id, Position) is Some(el) else { return }
  let rect_opt : (Double, Double, Double, Double)? = try {
    let r = el.get_bounding_client_rect()
    Some((r.x(), r.y(), r.width(), r.height()))
  } catch {
    _ => None
  }
  guard rect_opt is Some((x, y, w, h)) else { return }
  if w <= 0.0 && h <= 0.0 {
    return
  }
  el.set_style_property("position", "fixed")
  el.set_style_property("left", "\{x}px")
  el.set_style_property("top", "\{y}px")
  el.set_style_property("width", "\{w}px")
  el.set_style_property("height", "\{h}px")
  el.set_style_property("margin", "0px")
  el.set_style_property("box-sizing", "border-box")
  el.set_style_property("pointer-events", "none")
  el.set_style_property("z-index", "9999")
}

///|
/// Attach a WAAPI `DomMotion` compositor driver to `surface`, registering
/// `MotionOps[Int32]` via `surface.set_motion_ops(...)`.
pub fn DomMotion::attach(surface : @UiNativeDom.DomNativeSurface) -> DomMotion {
  let host = DomMotion::new(fn(id, _ch) { surface.element_of(id) })
  surface.set_motion_ops(Some(host.motion_ops()))
  host
}

///|
/// Convert `@UiNative.AnimTransition` into `@MotionCurve.Curve`.
pub fn curve_of_transition(tr : @UiNative.AnimTransition) -> @MotionCurve.Curve {
  match tr {
    Immediate => Instant
    Timing(duration_ms~, easing~, delay_ms~) => {
      let dur = duration_ms / 1000.0
      let delay = (delay_ms / 1000.0).max(0.0)
      if dur <= 0.0 && delay <= 0.0 {
        return Instant
      }
      match easing {
        Linear => @MotionCurve.Curve::timing(dur, ease=Linear, delay~)
        EaseIn => @MotionCurve.Curve::timing(dur, ease=InCubic, delay~)
        EaseOut => @MotionCurve.Curve::timing(dur, ease=OutCubic, delay~)
        EaseInOut => @MotionCurve.Curve::timing(dur, ease=InOutCubic, delay~)
        CubicBezier(x1, y1, x2, y2) =>
          @MotionCurve.Curve::timing(dur, ease=Bezier(x1, y1, x2, y2), delay~)
        Spring(stiffness~, damping~, mass~) =>
          @MotionCurve.Curve::spring(
            @MotionCore.Spring::new(stiffness~, damping~, mass~),
            play_in=dur,
            delay~,
          )
      }
    }
    Spring(stiffness~, damping~, mass~, velocity~) =>
      @MotionCurve.Curve::spring(
        @MotionCore.Spring::new(stiffness~, damping~, mass~, velocity~),
      )
  }
}

///|
fn rgba_sample(c : @TailwindTokens.RgbaColor) -> @MotionLower.Sample {
  Rgba(
    c.r().to_double() / 255.0,
    c.g().to_double() / 255.0,
    c.b().to_double() / 255.0,
    c.a().to_double() / 255.0,
  )
}

///|
fn corner_radius_of(cr : @TailwindTokens.CornerRadiiSpec?) -> Double {
  match cr {
    Some(spec) if spec.curve != Square =>
      spec.tl.max(spec.tr).max(spec.br).max(spec.bl).max(0.0)
    _ => 0.0
  }
}

///|
fn uniform_border_of(
  bs : @TailwindTokens.BorderSides?,
) -> (Double, @MotionLower.Sample)? {
  match bs {
    None => Some((0.0, Rgba(0.0, 0.0, 0.0, 0.0)))
    Some(s) if !s.is_visible() => Some((0.0, Rgba(0.0, 0.0, 0.0, 0.0)))
    Some(s) =>
      if s.top_width == s.right_width &&
        s.top_width == s.bottom_width &&
        s.top_width == s.left_width &&
        s.top_color == s.right_color &&
        s.top_color == s.bottom_color &&
        s.top_color == s.left_color {
        Some(
          (
            s.top_width,
            rgba_sample(@TailwindTokens.RgbaColor::from_u32(s.top_color)),
          ),
        )
      } else {
        None
      }
  }
}

///|
fn DomMotion::node_size(
  self : DomMotion,
  node_id : Int32,
) -> (Double, Double) {
  match self.backend.presentation_rect(node_id) {
    Some((_, _, w, h)) => (w, h)
    None =>
      match self.resolve_frame {
        Some(f) =>
          match f(node_id) {
            Some(r) => (r.w, r.h)
            None => (0.0, 0.0)
          }
        None => (0.0, 0.0)
      }
  }
}

///|
fn affine_sample_of(
  w : Double,
  h : Double,
  tr : @FabricStyle.Transform2D,
) -> @MotionLower.Sample {
  Affine(
    @MotionUi.centered_affine(
      w,
      h,
      tx=tr.tx,
      ty=tr.ty,
      sx=tr.sx,
      sy=tr.sy,
      rotate_deg=tr.rotate_deg,
    ),
  )
}

///|
fn presence_changes(
  w : Double,
  h : Double,
  effect : @UiNative.PresenceEffect,
  curve : @MotionCurve.Curve,
  entering : Bool,
) -> Array[@MotionUi.Change] {
  let out : Array[@MotionUi.Change] = []
  let (op_a, op_b) = if entering { (0.0, 1.0) } else { (1.0, 0.0) }
  match effect {
    None => ()
    Fade =>
      out.push(
        @MotionUi.Change::new(
          Opacity,
          from=Scalar(op_a),
          to=Scalar(op_b),
          curve~,
        ),
      )
    Grow(scale~) => {
      out.push(
        @MotionUi.Change::new(
          Opacity,
          from=Scalar(op_a),
          to=Scalar(op_b),
          curve~,
        ),
      )
      let scaled = @MotionLower.Sample::Affine(
        @MotionUi.centered_affine(w, h, sx=scale, sy=scale),
      )
      let rest = @MotionLower.Sample::Affine(@MotionUi.centered_affine(w, h))
      let (from_m, to_m) = if entering {
        (scaled, rest)
      } else {
        (rest, scaled)
      }
      out.push(
        @MotionUi.Change::new(AffineTransform, from=from_m, to=to_m, curve~),
      )
    }
    Pop(scale~) => {
      let pop_curve = if entering && curve is Timing(..) {
        @MotionCurve.Curve::pop(seconds=curve.duration().max(0.22))
      } else {
        curve
      }
      out.push(
        @MotionUi.Change::new(
          Opacity,
          from=Scalar(op_a),
          to=Scalar(op_b),
          curve=pop_curve,
        ),
      )
      let scaled = @MotionLower.Sample::Affine(
        @MotionUi.centered_affine(w, h, sx=scale, sy=scale),
      )
      let rest = @MotionLower.Sample::Affine(@MotionUi.centered_affine(w, h))
      let (from_m, to_m) = if entering {
        (scaled, rest)
      } else {
        (rest, scaled)
      }
      out.push(
        @MotionUi.Change::new(
          AffineTransform,
          from=from_m,
          to=to_m,
          curve=pop_curve,
        ),
      )
    }
    Slide(dx~, dy~) => {
      out.push(
        @MotionUi.Change::new(
          Opacity,
          from=Scalar(op_a),
          to=Scalar(op_b),
          curve~,
        ),
      )
      if entering {
        out.push(
          @MotionUi.Change::new(
            Position,
            from=Point(dx, dy),
            to=Point(0.0, 0.0),
            curve~,
            mode=Residual,
          ),
        )
      } else {
        let shifted = @MotionLower.Sample::Affine(
          @MotionUi.centered_affine(w, h, tx=dx, ty=dy),
        )
        let rest = @MotionLower.Sample::Affine(@MotionUi.centered_affine(w, h))
        out.push(
          @MotionUi.Change::new(
            AffineTransform,
            from=rest,
            to=shifted,
            curve~,
          ),
        )
      }
    }
  }
  out
}

///|
/// Snapshot cumulative compositor delegation counters on `self`.
pub fn DomMotion::stats(self : DomMotion) -> DomMotionStats {
  {
    frame_anims: self.frame_anims,
    visual_anims: self.visual_anims,
    enter_anims: self.enter_anims,
    retire_anims: self.retire_anims,
  }
}

///|
/// Build the `@UiNativeReconciler.MotionOps[Int32]` vtable backed by `self`.
pub fn DomMotion::motion_ops(
  self : DomMotion,
) -> @UiNativeReconciler.MotionOps[Int32] {
  @UiNativeReconciler.MotionOps::make(
    animate_frame=fn(node_id, from_rect, to_rect, tr) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let changes : Array[@MotionUi.Change] = []
      if (from_rect.x - to_rect.x).abs() > 0.5 ||
        (from_rect.y - to_rect.y).abs() > 0.5 {
        // Pure compositor FLIP translation: translate(dx, dy) -> translate(0, 0)
        // with composite="add", avoiding main-thread Layout/Paint overhead.
        changes.push(
          @MotionUi.Change::new(
            Position,
            from=Point(from_rect.x, from_rect.y),
            to=Point(to_rect.x, to_rect.y),
            curve~,
            mode=Residual,
          ),
        )
      }
      if (from_rect.w - to_rect.w).abs() > 0.5 ||
        (from_rect.h - to_rect.h).abs() > 0.5 {
        changes.push(
          @MotionUi.Change::new(
            Bounds,
            from=Point(from_rect.w, from_rect.h),
            to=Point(to_rect.w, to_rect.h),
            curve~,
            mode=FromPresentation,
          ),
        )
      }
      if !changes.is_empty() {
        self.frame_anims += 1
        self.backend.apply(node_id, changes)
      }
    },
    animate_visuals=fn(node_id, prev_vis, next_vis, patch, tr) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let changes : Array[@MotionUi.Change] = []
      if !(patch.opacity is Keep) &&
        prev_vis.view.opacity != next_vis.view.opacity {
        changes.push(
          @MotionUi.Change::new(
            Opacity,
            from=Scalar(prev_vis.view.opacity),
            to=Scalar(next_vis.view.opacity),
            curve~,
          ),
        )
      }
      if !(patch.transform is Keep) &&
        prev_vis.view.transform != next_vis.view.transform {
        let (w, h) = self.node_size(node_id)
        changes.push(
          @MotionUi.Change::new(
            AffineTransform,
            from=affine_sample_of(w, h, prev_vis.view.transform),
            to=affine_sample_of(w, h, next_vis.view.transform),
            curve~,
          ),
        )
      }
      if next_vis.chrome_mode is Styled {
        if !(patch.background is Keep) &&
          prev_vis.view.background != next_vis.view.background {
          changes.push(
            @MotionUi.Change::new(
              BackgroundColor,
              from=rgba_sample(prev_vis.view.background),
              to=rgba_sample(next_vis.view.background),
              curve~,
            ),
          )
        }
        if !(patch.corner_radii is Keep) {
          let r0 = corner_radius_of(prev_vis.view.corner_radii)
          let r1 = corner_radius_of(next_vis.view.corner_radii)
          if r0 != r1 {
            changes.push(
              @MotionUi.Change::new(
                CornerRadius,
                from=Scalar(r0),
                to=Scalar(r1),
                curve~,
              ),
            )
          }
        }
        if !(patch.border_sides is Keep) {
          match
            (
              uniform_border_of(prev_vis.view.border_sides),
              uniform_border_of(next_vis.view.border_sides),
            ) {
            (Some((w0, c0)), Some((w1, c1))) => {
              if w0 != w1 {
                changes.push(
                  @MotionUi.Change::new(
                    BorderWidth,
                    from=Scalar(w0),
                    to=Scalar(w1),
                    curve~,
                  ),
                )
              }
              if c0 != c1 {
                changes.push(
                  @MotionUi.Change::new(BorderColor, from=c0, to=c1, curve~),
                )
              }
            }
            _ => ()
          }
        }
      }
      if !changes.is_empty() {
        self.visual_anims += 1
        self.backend.apply(node_id, changes)
      }
    },
    animate_presence_enter=fn(node_id, effect, tr) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let (w, h) = self.node_size(node_id)
      let changes = presence_changes(w, h, effect, curve, true)
      if !changes.is_empty() {
        self.enter_anims += 1
        self.backend.apply(node_id, changes)
      }
    },
    retire_node=fn(node_id, effect, tr, finalize) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return false
      }
      let (w, h) = self.node_size(node_id)
      let changes = presence_changes(w, h, effect, curve, false)
      if changes.is_empty() {
        return false
      }
      self.retire_anims += 1
      self.lock_retiring_element(node_id)
      let invoked : Ref[Bool] = { val: false }
      let accepted = self.backend.retire(node_id, changes, fn() {
        if !invoked.val {
          invoked.val = true
          finalize()
        }
      })
      // In headless Node/Bun where WAAPI is unavailable, WaapiBackend::retire
      // invokes finalize() synchronously once; return true when already invoked
      // so UiNativeReconciler never double-calls finalize().
      accepted || invoked.val
    },
    presentation_frame=fn(node_id) {
      match self.backend.presentation_rect(node_id) {
        Some((x, y, w, h)) => Some(@Taffy.Rect::new(x~, y~, w~, h~))
        None =>
          match self.resolve_frame {
            Some(f) => f(node_id)
            None => None
          }
      }
    },
    cancel_node=fn(node_id) { self.backend.cancel(node_id) },
  )
}
