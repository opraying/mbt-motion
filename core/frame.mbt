///|
/// A 2D affine matrix `[a b c d e f]` (canvas order): x' = a x + c y + e.
#derive(Eq, Debug)
pub(all) struct Matrix {
  a : Double
  b : Double
  c : Double
  d : Double
  e : Double
  f : Double
}

///|
pub let identity : Matrix = { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0, }

///|
/// `m * n`: apply `n` first.
pub fn Matrix::multiply(m : Matrix, n : Matrix) -> Matrix {
  {
    a: m.a * n.a + m.c * n.b,
    b: m.b * n.a + m.d * n.b,
    c: m.a * n.c + m.c * n.d,
    d: m.b * n.c + m.d * n.d,
    e: m.a * n.e + m.c * n.f + m.e,
    f: m.b * n.e + m.d * n.f + m.f,
  }
}

///|
/// Translate by `offset`, rotate by `rotate` degrees, then scale: T * R * S.
pub fn Matrix::pose(
  offset : (Double, Double),
  rotate : Double,
  scale : (Double, Double),
) -> Matrix {
  let radians = rotate * @math.PI / 180.0
  let cos = @math.cos(radians)
  let sin = @math.sin(radians)
  {
    a: cos * scale.0,
    b: sin * scale.0,
    c: -sin * scale.1,
    d: cos * scale.1,
    e: offset.0,
    f: offset.1,
  }
}

///|
pub fn Value::num(self : Value) -> Double {
  match self {
    Num(x) => x
    _ => abort("expected a number")
  }
}

///|
pub fn Value::vec(self : Value) -> (Double, Double) {
  match self {
    Vec(x, y) => (x, y)
    _ => abort("expected a vector")
  }
}

///|
pub fn Value::color(self : Value) -> (Double, Double, Double, Double) {
  match self {
    Color(r, g, b, a) => (r, g, b, a)
    _ => abort("expected a color")
  }
}

///|
pub fn Value::flag(self : Value) -> Bool {
  match self {
    Flag(x) => x
    _ => abort("expected a boolean")
  }
}

///|
pub fn Value::text(self : Value) -> String {
  match self {
    Text(x) => x
    _ => abort("expected a string")
  }
}

///|
/// One node at one instant; mirrors motionir's `NodeState`.
#derive(Debug)
pub(all) struct NodeState {
  id : String
  kind : String
  matrix : Matrix
  world : Matrix
  local_opacity : Double
  opacity : Double
  visible : Bool
  size : (Double, Double)
  fill : (Double, Double, Double, Double)
  radius : Double
  stroke_width : Double
  stroke_color : (Double, Double, Double, Double)
  content : String?
}

///|
pub(all) struct Frame {
  time : Double
  nodes : Map[String, NodeState]
  order : Array[String]
}

///|
/// Evaluates every node at time `t`, parents before children.
pub fn frame(scene : Scene, t : Double) -> Frame {
  let nodes = Map([])
  let order = []
  fn visit(id : String, parent : NodeState?) {
    guard scene.nodes.get(id) is Some(node) else { return }
    let at = (property : Property) => value(scene, id, property, t)
    let matrix = Matrix::pose(
      at(Offset).vec(),
      at(Rotate).num(),
      at(Scale).vec(),
    )
    let local_opacity = at(Opacity).num()
    let (world, opacity, shown) = match parent {
      Some(p) =>
        (p.world.multiply(matrix), local_opacity * p.opacity, p.visible)
      None => (matrix, local_opacity, true)
    }
    let state = {
      id,
      kind: node.kind(),
      matrix,
      world,
      local_opacity,
      opacity,
      visible: at(Visible).flag() && opacity > 0.0 && shown,
      size: at(Size).vec(),
      fill: at(Fill).color(),
      radius: at(Radius).num(),
      stroke_width: at(StrokeWidth).num(),
      stroke_color: at(StrokeColor).color(),
      content: if node is Text(_, _, _) {
        Some(at(Content).text())
      } else {
        None
      },
    }
    nodes[id] = state
    order.push(id)
    if node is Group(children) {
      for child in children {
        visit(child, Some(state))
      }
    }
  }

  visit(scene.root, None)
  { time: t, nodes, order, }
}
