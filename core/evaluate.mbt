///|
fn lerp(a : Double, b : Double, u : Double) -> Double {
  a + (b - a) * u
}

///|
fn clamp(x : Double, low : Double, high : Double) -> Double {
  if x < low {
    low
  } else if x > high {
    high
  } else {
    x
  }
}

///|
/// One coordinate of the cubic Bezier through (0,0), (a,·), (b,·), (1,1).
pub fn bezier(a : Double, b : Double, t : Double) -> Double {
  let s = 1.0 - t
  3.0 * a * s * s * t + 3.0 * b * s * t * t + t * t * t
}

///|
/// Eased progress for linear progress `p`. Cubic curves are solved for x by
/// 40 bisection steps, as motionir does.
pub fn ease(curve : Ease, p : Double) -> Double {
  match curve {
    Linear => p
    Step => if p >= 1.0 { 1.0 } else { 0.0 }
    Cubic(x1, y1, x2, y2) => {
      if p <= 0.0 {
        return 0.0
      }
      if p >= 1.0 {
        return 1.0
      }
      let mut low = 0.0
      let mut high = 1.0
      for _ in 0..<40 {
        let middle = (low + high) / 2.0
        if bezier(x1, x2, middle) < p {
          low = middle
        } else {
          high = middle
        }
      }
      bezier(y1, y2, (low + high) / 2.0)
    }
  }
}

///|
/// Interpolates two values of one property; discrete values switch as soon
/// as `u > 0`.
pub fn mix(a : Value, b : Value, u : Double) -> Value {
  match (a, b) {
    (Num(x), Num(y)) => Num(lerp(x, y, u))
    (Vec(x0, y0), Vec(x1, y1)) => Vec(lerp(x0, x1, u), lerp(y0, y1, u))
    (Color(r0, g0, b0, a0), Color(r1, g1, b1, a1)) =>
      Color(lerp(r0, r1, u), lerp(g0, g1, u), lerp(b0, b1, u), lerp(a0, a1, u))
    _ => if u <= 0.0 { a } else { b }
  }
}

///|
/// Value of a key list at clock reading `u`: holds before the first key and
/// after the last, eases between neighbours by the earlier key's ease.
pub fn sample_keys(property : Property, keys : Array[Key], u : Double) -> Value {
  let mut segment = -1
  for i in 0..<keys.length() {
    if keys[i].at <= u {
      segment = i
    }
  }
  if segment < 0 {
    return keys[0].value
  }
  if segment >= keys.length() - 1 {
    return keys[keys.length() - 1].value
  }
  let a = keys[segment]
  let b = keys[segment + 1]
  let p = clamp((u - a.at) / (b.at - a.at), 0.0, 1.0)
  let q = if property.is_discrete() && !(a.ease is Step) {
    p
  } else {
    ease(a.ease, p)
  }
  mix(a.value, b.value, q)
}

///|
/// Value of a range input with no events: its initial value, clamped.
pub fn range_value(scene : Scene, id : String) -> Double? {
  match scene.inputs.get(id) {
    Some(Range(min, max, initial)) => Some(clamp(initial, min, max))
    _ => None
  }
}

///|
/// Reading of clock `id` at global time `t`.
pub fn clock_at(scene : Scene, id : String, t : Double) -> Double {
  if id == TIME {
    return if t > 0.0 { t } else { 0.0 }
  }
  match scene.clocks.get(id) {
    Some(Span(parent, start, duration)) =>
      clamp(clock_at(scene, parent, t) - start, 0.0, duration)
    Some(Loop(parent, period)) =>
      (clock_at(scene, parent, t) % period + period) % period
    None =>
      match range_value(scene, id) {
        Some(v) => v
        None => abort("unknown clock \{id}")
      }
  }
}

///|
/// Resolves `match` bindings by each choice input's initial value. `None`
/// means no case applies and the property keeps its default.
pub fn resolve(scene : Scene, binding : Binding) -> Binding? {
  match binding {
    Match(input, cases, default) => {
      let chosen = match scene.inputs.get(input) {
        Some(Choice(_, initial, _, _)) => cases.get(initial)
        _ => None
      }
      match (if chosen is Some(_) { chosen } else { default }) {
        Some(next) => resolve(scene, next)
        None => None
      }
    }
    other => Some(other)
  }
}

///|
fn text_size(content : String, font_size : Double) -> Value {
  Vec(content.length().to_double() * font_size * 0.56, font_size * 1.25)
}

///|
fn binding_value(
  scene : Scene,
  property : Property,
  binding : Binding?,
  t : Double,
) -> Value {
  match binding {
    Some(Const(v)) => v
    Some(Keys(clock, keys)) =>
      sample_keys(property, keys, clock_at(scene, clock, t))
    Some(Match(_, _, _)) =>
      binding_value(scene, property, resolve(scene, binding.unwrap()), t)
    None => property.default_value()
  }
}

///|
/// The value of `property` on node `node` at time `t`, with every input at
/// its initial value. Text without a size binding is sized from its content.
pub fn value(
  scene : Scene,
  node : String,
  property : Property,
  t : Double,
) -> Value {
  match scene.binding(node, property) {
    Some(binding) => binding_value(scene, property, Some(binding), t)
    None =>
      match (property, scene.nodes.get(node)) {
        (Size, Some(Text(_, font_size, _))) =>
          match value(scene, node, Content, t) {
            Text(content) => text_size(content, font_size)
            _ => property.default_value()
          }
        _ => property.default_value()
      }
  }
}
