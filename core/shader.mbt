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
/// A fragment shader filling the node's box. `source` is WGSL defining
/// `shade`; see DESIGN.md.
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
/// float slots laid out by WGSL's uniform rules for the generated struct
/// `{ time: f32, size: vec2f, <uniforms...> }`: `f32` aligned to 1 slot,
/// `vec2f` to 2, `vec4f` to 4, zero padding between, and the whole block
/// rounded up to 4 slots (16 bytes). So `(time, 0, width, height)`, then
/// each uniform in order: `Num` as `x`, `Vec` as `(x, y)`, `Color` as
/// straight `(r, g, b, a)`. `time` is the node's clock (scene time, less
/// any replicator delay). Empty for other kinds.
pub fn NodeFrame::uniform_block(self : NodeFrame) -> Array[Double] {
  guard self.kind is Shader(_) else { return [] }
  let out = [self.clock, 0.0, self.size.0, self.size.1]
  let put = (align : Int32, xs : Array[Double]) => {
    while out.length() % align != 0 {
      out.push(0.0)
    }
    out.append(xs)
  }
  for v in self.uniforms {
    match v {
      Num(x) => put(1, [x])
      Vec(x, y) => put(2, [x, y])
      Color(c) | Paint(Solid(c)) => put(4, [c.r, c.g, c.b, c.a])
      _ => put(1, [0.0])
    }
  }
  while out.length() % 4 != 0 {
    out.push(0.0)
  }
  out
}
