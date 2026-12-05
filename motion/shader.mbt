///|
/// A shader uniform of type `float` starting at `init`.
pub fn float(name : String, init : Double) -> Uniform {
  { name, init: Num(init), }
}

///|
/// A shader uniform of type `float2`.
pub fn float2(name : String, init : (Double, Double)) -> Uniform {
  { name, init: Vec(init.0, init.1), }
}

///|
/// A shader uniform of type `float4`, a straight sRGB colour.
pub fn rgba(name : String, init : Color) -> Uniform {
  { name, init: Color(init), }
}

///|
/// Shader source and the uniforms it reads, ready for `Builder::shader`.
pub struct Effect {
  source : String
  uniforms : Array[Uniform]
}

///|
/// A shader node handle: `node` has the usual properties; `num`, `vec` and
/// `color` give its uniforms as typed properties.
pub struct ShaderNode {
  node : Node
  uniforms : Array[Uniform]
}

///|
fn ShaderNode::find(self : ShaderNode, name : String) -> (Int32, Value) {
  for k, u in self.uniforms {
    if u.name == name {
      return (k, u.init)
    }
  }
  abort("shader has no uniform \{name}")
}

///|
/// The `float` uniform `name`.
pub fn ShaderNode::num(self : ShaderNode, name : String) -> Prop[Double] {
  let (k, init) = self.find(name)
  guard init is Num(_) else { abort("uniform \{name} is not a float") }
  prop(self.node.id, Uniform(k), x => Num(x))
}

///|
/// The `float2` uniform `name`.
pub fn ShaderNode::vec(
  self : ShaderNode,
  name : String,
) -> Prop[(Double, Double)] {
  let (k, init) = self.find(name)
  guard init is Vec(_, _) else { abort("uniform \{name} is not a float2") }
  prop(self.node.id, Uniform(k), vec)
}

///|
/// The `float4` colour uniform `name`.
pub fn ShaderNode::color(self : ShaderNode, name : String) -> Prop[Color] {
  let (k, init) = self.find(name)
  guard init is Color(_) else { abort("uniform \{name} is not a colour") }
  prop(self.node.id, Uniform(k), c => Color(c))
}

///|
fn is_identifier(s : String) -> Bool {
  if s.is_empty() {
    return false
  }
  for i, c in s {
    let letter = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
    if !(letter || (i > 0 && c >= '0' && c <= '9')) {
      return false
    }
  }
  true
}

///|
/// A box of `size` centred on `at`, filled by a GPU fragment shader.
/// `source` defines `float4 shade(float2 uv, constant Uniforms& u)`
/// (Metal Shading Language; see DESIGN.md); `u.time`, `u.size` and every
/// declared uniform are read each frame from the scene.
pub fn Builder::shader(
  self : Builder,
  size~ : (Double, Double),
  source~ : String,
  uniforms~ : Array[Uniform] = [],
  name? : String,
  parent? : Node,
  at? : (Double, Double),
  anchor? : (Double, Double),
  rotation? : Double,
  scale? : Double,
  opacity? : Double,
  visible? : Bool,
  z? : Int32,
  clip? : Bool,
  shadow? : Shadow,
) -> ShaderNode {
  if uniforms.length() > @core.max_uniforms {
    abort("a shader takes at most \{@core.max_uniforms} uniforms")
  }
  for i, u in uniforms {
    if !is_identifier(u.name) || u.name == "time" || u.name == "size" {
      abort("bad uniform name '\{u.name}'")
    }
    if uniforms[:i].iter().any(o => o.name == u.name) {
      abort("duplicate uniform \{u.name}")
    }
    guard u.init is (Num(_) | Vec(_, _) | Color(_)) else {
      abort("uniform \{u.name} must be a float, float2 or colour")
    }
  }
  let n = self.create(
    Shader({ source, uniforms, }),
    "shader",
    size~,
    name?,
    parent?,
    at?,
    anchor?,
    rotation?,
    scale?,
    opacity?,
    visible?,
    z?,
    clip?,
    shadow?,
  )
  for k, u in uniforms {
    self.nodes[n.id].base[Uniform(k)] = u.init
  }
  { node: n, uniforms, }
}
