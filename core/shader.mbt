///|
/// A named shader input. It is an ordinary animatable property of the node
/// (`Uniform(k)` for the k-th declared uniform); `init` is its base value
/// and fixes its type: `Num`, `Vec` or `Color`.
#derive(Eq, Debug)
pub(all) struct Uniform {
  name : String
  init : Value
}

///|
/// A fragment shader filling the node's box. `source` is backend shader
/// text (Metal Shading Language on macOS) defining `shade`; see DESIGN.md.
#derive(Eq, Debug)
pub(all) struct Shader {
  source : String
  uniforms : Array[Uniform]
}

///|
/// Most uniforms one shader may declare (slot space per node).
pub let max_uniforms : Int32 = 32

///|
/// The uniform block a shader node's draw sees at this frame, as 32-bit
/// float slots in four-float rows: `(time, 0, width, height)`, then one row
/// per uniform: `Num` as `(x, 0, 0, 0)`, `Vec` as `(x, y, 0, 0)`, `Color`
/// as straight `(r, g, b, a)`. `time` is the node's clock (scene time, less
/// any replicator delay). Empty for other kinds.
pub fn NodeFrame::uniform_block(self : NodeFrame) -> Array[Double] {
  guard self.kind is Shader(_) else { return [] }
  let out = [self.clock, 0.0, self.size.0, self.size.1]
  for v in self.uniforms {
    match v {
      Num(x) => out.append([x, 0.0, 0.0, 0.0])
      Vec(x, y) => out.append([x, y, 0.0, 0.0])
      Color(c) | Paint(Solid(c)) => out.append([c.r, c.g, c.b, c.a])
      _ => out.append([0.0, 0.0, 0.0, 0.0])
    }
  }
  out
}
