///|
/// A yes/no fact about one moment of a trace.
pub type Pred = (@MotionCore.Frame) -> Bool

///|
/// Whether the node named `key` is shown: it and all its ancestors are
/// visible. Opacity is not considered, so a node fading out is still shown.
pub fn shown(key : String) -> Pred {
  frame => frame.nodes.iter().any(n => n.key == key && n.visible)
}

///|
/// Whether the node named `key` draws something (see `bounds`).
pub fn drawn(key : String) -> Pred {
  frame => bounds(frame, key) is Some(_)
}

///|
/// Whether everything `key` draws lies inside `area`. False when it draws
/// nothing.
pub fn on_stage(key : String, area : Box) -> Pred {
  frame => {
    match bounds(frame, key) {
      Some(b) => area.contains(b)
      None => false
    }
  }
}

///|
/// Whether the bounds of `a` and `b` share area. Bounds are boxes, so two
/// shapes can pass this while their outlines do not touch.
pub fn overlaps(a : String, b : String) -> Pred {
  frame => {
    match (bounds(frame, a), bounds(frame, b)) {
      (Some(x), Some(y)) => x.overlaps(y)
      _ => false
    }
  }
}

///|
/// Whether `a` and `b` both draw and their bounds do not share area.
pub fn apart(a : String, b : String) -> Pred {
  frame => {
    match (bounds(frame, a), bounds(frame, b)) {
      (Some(x), Some(y)) => !x.overlaps(y)
      _ => false
    }
  }
}

///|
/// Distance between the bounds of `a` and `b` at this moment; `None` when
/// either draws nothing. 0 when they touch or overlap.
pub fn gap(frame : @MotionCore.Frame, a : String, b : String) -> Double? {
  match (bounds(frame, a), bounds(frame, b)) {
    (Some(x), Some(y)) => Some(x.gap(y))
    _ => None
  }
}

///|
/// Whether `a` and `b` both draw and their bounds are at least `min` apart.
pub fn gap_at_least(a : String, b : String, min : Double) -> Pred {
  frame => {
    match gap(frame, a, b) {
      Some(g) => g >= min
      None => false
    }
  }
}
