///|
/// The id of the global clock: seconds since the scene started, never negative.
pub const TIME : String = "time"

///|
#derive(Eq, Debug)
pub(all) enum Ease {
  Linear
  Step
  Cubic(Double, Double, Double, Double)
}

///|
/// A property value. Vectors are `Vec`, colours are straight RGBA in 0..1.
#derive(Eq, Debug)
pub(all) enum Value {
  Num(Double)
  Vec(Double, Double)
  Color(Double, Double, Double, Double)
  Flag(Bool)
  Text(String)
}

///|
#derive(Eq, Hash, Debug)
pub(all) enum Property {
  Offset
  Rotate
  Scale
  Opacity
  Size
  Fill
  Radius
  StrokeWidth
  StrokeColor
  Visible
  Content
}

///|
pub let properties : ReadOnlyArray[Property] = [
  Offset,
  Rotate,
  Scale,
  Opacity,
  Size,
  Fill,
  Radius,
  StrokeWidth,
  StrokeColor,
  Visible,
  Content,
]

///|
pub fn Property::name(self : Property) -> String {
  match self {
    Offset => "offset"
    Rotate => "rotate"
    Scale => "scale"
    Opacity => "opacity"
    Size => "size"
    Fill => "fill"
    Radius => "radius"
    StrokeWidth => "strokeWidth"
    StrokeColor => "strokeColor"
    Visible => "visible"
    Content => "content"
  }
}

///|
pub fn Property::parse(name : String) -> Property? {
  for p in properties {
    if p.name() == name {
      return Some(p)
    }
  }
  None
}

///|
/// Discrete properties jump between keys instead of interpolating.
pub fn Property::is_discrete(self : Property) -> Bool {
  self is (Visible | Content)
}

///|
pub fn Property::default_value(self : Property) -> Value {
  match self {
    Offset => Vec(0.0, 0.0)
    Rotate => Num(0.0)
    Scale => Vec(1.0, 1.0)
    Opacity => Num(1.0)
    Size => Vec(0.0, 0.0)
    Fill => Color(0.0, 0.0, 0.0, 0.0)
    Radius => Num(0.0)
    StrokeWidth => Num(0.0)
    StrokeColor => Color(0.0, 0.0, 0.0, 0.0)
    Visible => Flag(true)
    Content => Text("")
  }
}

///|
#derive(Eq, Debug)
pub(all) struct Key {
  at : Double
  value : Value
  ease : Ease
}

///|
#derive(Eq, Debug)
pub(all) enum Binding {
  Const(Value)
  Keys(String, Array[Key])
  Match(String, Map[String, Binding], Binding?)
}

///|
#derive(Eq, Debug)
pub(all) enum Node {
  Group(Array[String])
  Rect
  Ellipse
  Path(Array[(Double, Double)], Bool)
  Text(String, Double, Double)
  Image(String)
  Hole
}

///|
pub fn Node::kind(self : Node) -> String {
  match self {
    Group(_) => "group"
    Rect => "rect"
    Ellipse => "ellipse"
    Path(_, _) => "path"
    Text(_, _, _) => "text"
    Image(_) => "image"
    Hole => "hole"
  }
}

///|
/// A clock reads its parent (another clock, `time`, or a range input).
#derive(Eq, Debug)
pub(all) enum Clock {
  Span(String, Double, Double)
  Loop(String, Double)
}

///|
pub fn Clock::parent(self : Clock) -> String {
  match self {
    Span(parent, _, _) | Loop(parent, _) => parent
  }
}

///|
#derive(Eq, Debug)
pub(all) enum Input {
  Choice(Array[String], String, Double, Ease)
  Range(Double, Double, Double)
}

///|
/// motionir's `SceneIR`. Tables keep JSON key order.
#derive(Eq, Debug)
pub(all) struct Scene {
  size : (Double, Double)
  duration : Double
  root : String
  nodes : Map[String, Node]
  bindings : Map[String, Map[Property, Binding]]
  clocks : Map[String, Clock]
  inputs : Map[String, Input]
  parents : Map[String, String]
}

///|
pub fn Scene::binding(
  self : Scene,
  node : String,
  property : Property,
) -> Binding? {
  match self.bindings.get(node) {
    Some(table) => table.get(property)
    None => None
  }
}
