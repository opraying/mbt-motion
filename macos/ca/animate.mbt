///|
fn timing_function(timing : @lower.Timing) -> @QuartzCore.CAMediaTimingFunction {
  match timing {
    Linear =>
      match @QuartzCore.k_ca_media_timing_function_linear() {
        Some(name) =>
          @QuartzCore.CAMediaTimingFunction::function_with_name(name)
        None => abort("kCAMediaTimingFunctionLinear")
      }
    Cubic(x1, y1, x2, y2) =>
      @QuartzCore.CAMediaTimingFunction::function_with_control_points(
        x1, y1, x2, y2,
      )
  }
}

///|
let forever : Double = 1.0 / 0.0

///|
/// Applies one clock level. Spans begin at their start and hold both ends;
/// loops repeat forever. Only the outermost level is offset by `origin`.
fn set_level(
  timing : @QuartzCore.CAMediaTiming,
  level : @lower.Level,
  outermost : Bool,
) -> Unit {
  let base = if outermost { origin } else { 0.0 }
  match level {
    Span(begin, duration) => {
      timing.set_begin_time(base + begin)
      timing.set_duration(duration)
    }
    Loop(period) => {
      timing.set_begin_time(base)
      timing.set_duration(period)
      timing.set_repeat_count(forever)
    }
  }
  match @QuartzCore.k_ca_fill_mode_both() {
    Some(mode) => timing.set_fill_mode(mode)
    None => ()
  }
}

///|
/// One track as a keyframe animation inside one group per outer clock.
pub fn animation(
  track : @lower.Track,
  node : @core.Node,
) -> @QuartzCore.CAAnimation {
  let key_path = track.channel.key_path(node)
  let anim = @QuartzCore.CAKeyframeAnimation::animation_with_key_path(
    Some(ns(key_path)),
  )
  anim.set_values(
    Some(
      @Foundation.NSArray::from_objects(
        track.values.map(v => sample_object(track.channel, v)),
      ),
    ),
  )
  anim.set_key_times(
    Some(
      @Foundation.NSArrayOf::from_array(
        track.times.map(t => @Foundation.NSNumber::number_with_double(t)),
      ),
    ),
  )
  if track.discrete {
    match @QuartzCore.k_ca_animation_discrete() {
      Some(mode) => anim.set_calculation_mode(mode)
      None => ()
    }
  } else if track.timings.iter().any(t => !(t is Linear)) {
    anim.set_timing_functions(
      Some(
        @Foundation.NSArrayOf::from_array(track.timings.map(timing_function)),
      ),
    )
  }
  let depth = track.levels.length()
  set_level(anim.as_camediatiming(), track.levels[depth - 1], depth == 1)
  anim.as_caanimation().set_removed_on_completion(false)
  let mut current = anim.as_caanimation()
  for i = depth - 2; i >= 0; i = i - 1 {
    let group = @QuartzCore.CAAnimationGroup::new()
    group.set_animations(Some(@Foundation.NSArrayOf::from_array([current])))
    set_level(group.as_camediatiming(), track.levels[i], i == 0)
    group.as_caanimation().set_removed_on_completion(false)
    current = group.as_caanimation()
  }
  current
}

///|
/// Adds every track of `plan` to its layer.
pub fn Stage::animate(self : Stage, plan : @lower.Plan) -> Unit {
  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  for track in plan.tracks {
    guard self.handles.get(track.node) is Some(handle) else { continue }
    let node = self.scene.nodes[track.node]
    match self.animated.get(track.node) {
      Some(list) => list.push(track.channel)
      None => self.animated[track.node] = [track.channel]
    }
    handle
    .layer()
    .add_animation(
      animation(track, node),
      for_key=ns(track.channel.key_path(node)),
    )
  }
  @QuartzCore.CATransaction::commit()
}

///|
/// Removes every native animation (sampler mode).
pub fn Stage::stop(self : Stage) -> Unit {
  for _, handle in self.handles {
    handle.layer().remove_all_animations()
  }
  self.animated.clear()
}
