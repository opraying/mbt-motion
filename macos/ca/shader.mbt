///|
/// Shader nodes on WebGPU (opraying/mbt-webgpu over wgpu-native, Metal on
/// macOS). One device serves every node; a node presents to its own
/// `CAMetalLayer` surface (live) or renders into a texture that is read
/// back into its layer's contents (offscreen).

///|
/// The surfaces shader nodes present to, by surface id. The runtime keeps
/// this host and asks it for an id's `CAMetalLayer` when a node first
/// presents.
priv struct Surfaces {
  layers : Map[Int32, @QuartzCore.CAMetalLayer]
  sizes : Map[Int32, (Int32, Int32)]
}

///|
impl @gpu.GpuSurfaceHost for Surfaces with fn gpu_surface_source(self, id) {
  self.layers
  .get(id)
  .map(l => {
    let cf = @Objc2Runtime.bridge_to_cf(l)
    let addr = @Objc2Runtime.ptr_addr(cf.as_cftype().as_ptr())
    @gpu.GpuSurfaceSource::MetalLayer(addr.reinterpret_as_uint64())
  })
}

///|
impl @gpu.GpuSurfaceHost for Surfaces with fn gpu_surface_size(self, id) {
  self.sizes.get(id).unwrap_or((0, 0))
}

///|
impl @gpu.GpuSurfaceHost for Surfaces with fn present_readback(_, _, _, _, _) {
  ()
}

///|
/// A compiled shader program: its pipeline for one target format and the
/// layout of its single uniform binding.
priv struct Program {
  pipeline : @gpu.GpuRenderPipeline
  layout : @gpu.GpuBindGroupLayout
}

///|
/// The WebGPU runtime and device every shader node draws with.
priv struct Gpu {
  runtime : @native.WgpuRuntime
  device : @gpu.GpuDevice
  surfaces : Surfaces
  programs : Map[String, Result[Program, String]]
  mut next_surface : Int32
}

///|
let gpu_state : Ref[Result[Gpu, String]?] = Ref(None)

///|
fn gpu() -> Gpu? {
  match gpu_state.val {
    Some(Ok(g)) => return Some(g)
    Some(Err(_)) => return None
    None => ()
  }
  let surfaces = { layers: Map([]), sizes: Map([]), }
  let made = try {
    let runtime = @native.WgpuRuntime::new(surfaces, backend="metal")
    let device = runtime.context().device()
    Ok({ runtime, device, surfaces, programs: Map([]), next_surface: 1, })
  } catch {
    e => Err("\{e}")
  }
  if made is Err(e) {
    println("shader: no WebGPU device: \{e}")
  }
  gpu_state.val = Some(made)
  match made {
    Ok(g) => Some(g)
    Err(_) => None
  }
}

///|
/// The WGSL type a uniform's value is declared as.
fn wgsl_type(init : @core.Value) -> String {
  match init {
    Num(_) => "f32"
    Vec(_, _) => "vec2f"
    _ => "vec4f"
  }
}

///|
/// The full WGSL program for a shader node: the `Uniforms` struct its
/// uniforms define (laid out by WGSL's uniform rules, which
/// `NodeFrame::uniform_block` follows), the binding, the node's source
/// (which defines `shade`), and a full-box quad whose fragment
/// premultiplies `shade`'s straight colour.
pub fn wgsl_program(shader : @core.Shader) -> String {
  let fields = StringBuilder()
  for u in shader.uniforms {
    fields.write_string("  \{u.name}: \{wgsl_type(u.init)},\n")
  }
  let head =
    #|struct Uniforms {
    #|  time: f32,
    #|  size: vec2f,
    #|
  let tail =
    #|struct MotionVertex {
    #|  @builtin(position) position: vec4f,
    #|  @location(0) uv: vec2f,
    #|}
    #|@vertex
    #|fn motion_vertex(@builtin(vertex_index) vid: u32) -> MotionVertex {
    #|  let p = vec2f(f32(vid & 1u), f32(vid >> 1u));
    #|  var out: MotionVertex;
    #|  out.position = vec4f(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0, 1.0);
    #|  out.uv = p;
    #|  return out;
    #|}
    #|@fragment
    #|fn motion_fragment(v: MotionVertex) -> @location(0) vec4f {
    #|  let c = clamp(shade(v.uv, motion_uniforms), vec4f(0.0), vec4f(1.0));
    #|  return vec4f(c.rgb * c.a, c.a);
    #|}
    #|
  let binding = "@group(0) @binding(0) var<uniform> motion_uniforms: Uniforms;\n"
  "\{head}\{fields}};\n\{binding}\{shader.source}\n\{tail}"
}

///|
/// Errors the device reported for the calls in `body`, as one message.
fn scoped(device : @gpu.GpuDevice, body : () -> Unit raise) -> String? {
  device.push_error_scope()
  let raised = try {
    body()
    None
  } catch {
    e => Some("\{e}")
  }
  let reports = device.pop_error_scope()
  let messages = reports.map(r => r.message)
  if raised is Some(e) {
    messages.push(e)
  }
  if messages.is_empty() {
    None
  } else {
    Some(messages.join("\n"))
  }
}

///|
fn program(
  g : Gpu,
  shader : @core.Shader,
  format : @gpu.TextureFormat,
) -> Result[Program, String] {
  let source = wgsl_program(shader)
  let key = "\{format is BGRA8Unorm}\n\{source}"
  if g.programs.get(key) is Some(p) {
    return p
  }
  let mut made : Program? = None
  let error = scoped(g.device, () => {
    let code = g.device.create_shader_module(source, label="motion shader")
    let layout = g.device.create_bind_group_layout([
      {
        binding: 0U,
        visibility: @gpu.SHADER_STAGE_FRAGMENT,
        layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Uniform),
        has_dynamic_offset: false,
        min_binding_size: None,
      },
    ])
    let pipeline = g.device.create_render_pipeline(
      layout=g.device.create_pipeline_layout([layout]),
      code,
      vertex_entry_point="motion_vertex",
      fragment_module=code,
      fragment_entry_point="motion_fragment",
      targets=[Some({ format, blend: None, write_mask: @gpu.COLOR_WRITE_ALL, })],
      topology=TriangleStrip,
      label="motion shader",
    )
    made = Some({ pipeline, layout, })
  })
  let result = match (error, made) {
    (None, Some(p)) => Ok(p)
    (Some(e), _) => Err(e)
    (None, None) => Err("no pipeline")
  }
  g.programs[key] = result
  result
}

///|
/// A block of float slots as the bytes the GPU reads (32-bit, little endian).
fn pack(block : Array[Double]) -> Bytes {
  Bytes::makei(block.length() * 4, i => {
    let bits = Float::from_double(block[i / 4]).reinterpret_as_uint()
    (bits >> (8 * (i % 4))).to_byte()
  })
}

///|
fn unpack(bytes : Bytes) -> Array[Double] {
  Array::makei(bytes.length() / 4, k => {
    let mut bits = 0U
    for j in 0..<4 {
      bits = bits | (bytes[k * 4 + j].to_uint() << (8 * j))
    }
    Float::reinterpret_from_uint(bits).to_double()
  })
}

///|
/// The GPU objects of one node: its uniform buffer and bind group, and
/// where it draws: a configured surface (live) or a texture (offscreen),
/// each with the pixel size it was made for.
priv struct Target {
  buffer : @gpu.GpuBuffer
  group : @gpu.GpuBindGroup
  mut canvas : (@gpu.GpuCanvasContext, Int32, Int32)?
  mut texture : (@gpu.GpuTexture, Int32, Int32)?
}

///|
/// How a shader node reaches the screen: a `CAMetalLayer` sublayer that
/// WebGPU presents to each frame (live), or an offscreen texture read back
/// into the node layer's contents (snapshots, where `renderInContext`
/// cannot see Metal layers).
priv struct ShaderView {
  shader : @core.Shader
  host : @QuartzCore.CALayer
  metal : @QuartzCore.CAMetalLayer?
  scale : Double
  /// Surface id of `metal` in `Gpu::surfaces`.
  surface : Int32
  mut target : Target?
  /// The uniform block last handed to the GPU, as it reads it.
  mut sent : Array[Double]
  mut error : String?
}

///|
fn ShaderView::new(
  shader : @core.Shader,
  host : @QuartzCore.CALayer,
  scale : Double,
  offscreen : Bool,
) -> ShaderView {
  let (metal, surface) = if offscreen {
    (None, 0)
  } else {
    let m = @QuartzCore.CAMetalLayer::new()
    m.set_framebuffer_only(true)
    m.set_allows_next_drawable_timeout(true)
    let layer = m.as_calayer()
    layer.set_opaque(false)
    layer.set_contents_scale(scale)
    layer.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
    host.add_sublayer(layer)
    let id = match gpu() {
      Some(g) => {
        let id = g.next_surface
        g.next_surface += 1
        g.surfaces.layers[id] = m
        id
      }
      None => 0
    }
    (Some(m), id)
  }
  { shader, host, metal, scale, surface, target: None, sent: [], error: None, }
}

///|
fn ShaderView::fail(self : ShaderView, e : String) -> Unit {
  if self.error is None {
    println("shader: \{e}")
  }
  self.error = Some(e)
}

///|
/// The node's uniform buffer and bind group, made on first use.
fn ShaderView::target(
  self : ShaderView,
  g : Gpu,
  p : Program,
  size : Int32,
) -> Target raise {
  if self.target is Some(t) {
    return t
  }
  let buffer = g.device.create_buffer(
    size=size.to_uint64(),
    usage=@gpu.BUFFER_USAGE_UNIFORM | @gpu.BUFFER_USAGE_COPY_DST,
    label="motion uniforms",
  )
  let group = g.device.create_bind_group(p.layout, [
    { binding: 0U, resource: buffer.as_binding(), },
  ])
  let t = { buffer, group, canvas: None, texture: None, }
  self.target = Some(t)
  t
}

///|
/// Encodes and submits one draw of the shader into `view`.
fn draw_into(
  g : Gpu,
  p : Program,
  t : Target,
  view : @gpu.GpuTextureView,
) -> Unit raise {
  let enc = g.device.create_command_encoder(label="motion shader")
  let pass = enc.begin_render_pass([
    Some(@gpu.color_attachment(view, clear={ r: 0.0, g: 0.0, b: 0.0, a: 0.0, })),
  ])
  pass.set_pipeline(p.pipeline)
  pass.set_bind_group(0U, t.group)
  pass.draw(4U)
  pass.end()
  ignore(g.device.submit([enc.finish()]))
}

///|
/// Draws the node's shader for frame node `n` at its current size.
fn ShaderView::draw(self : ShaderView, n : @core.NodeFrame) -> Unit {
  let bytes = pack(n.uniform_block())
  let (w, h) = n.size
  let pw = (w * self.scale).ceil().to_int()
  let ph = (h * self.scale).ceil().to_int()
  guard pw > 0 && ph > 0 && gpu() is Some(g) else { return }
  let format : @gpu.TextureFormat = if self.metal is Some(_) {
    BGRA8Unorm
  } else {
    RGBA8Unorm
  }
  let p = match program(g, self.shader, format) {
    Ok(p) => p
    Err(e) => {
      self.fail(e)
      return
    }
  }
  let error = scoped(g.device, () => {
    let t = self.target(g, p, bytes.length())
    g.device.write_buffer(t.buffer, bytes[:])
    self.sent = unpack(bytes)
    let (uw, uh) = (pw.reinterpret_as_uint(), ph.reinterpret_as_uint())
    match self.metal {
      Some(m) => {
        m.as_calayer().set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
        m.as_calayer().set_position(@CoreFoundation.CGPoint::new(0.0, 0.0))
        g.surfaces.sizes[self.surface] = (pw, ph)
        let canvas = match t.canvas {
          Some((c, cw, ch)) if cw == pw && ch == ph => c
          old => {
            let c = match old {
              Some((c, _, _)) => c
              None => {
                let c = g.device.get_canvas_context(
                  self.surface,
                  width=uw,
                  height=uh,
                  format~,
                  usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
                )
                c.set_preserve_drawing_buffer(false)
                c
              }
            }
            c.configure(
              width=uw,
              height=uh,
              format~,
              usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
            )
            t.canvas = Some((c, pw, ph))
            c
          }
        }
        let view = canvas.get_current_texture_view()
        draw_into(g, p, t, view)
        g.runtime.end_frame()
      }
      None => {
        let texture = match t.texture {
          Some((tex, tw, th)) if tw == pw && th == ph => tex
          old => {
            if old is Some((tex, _, _)) {
              tex.destroy()
            }
            let tex = g.device.create_texture(
              width=uw,
              height=uh,
              format~,
              usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT |
                @gpu.TEXTURE_USAGE_COPY_SRC,
              label="motion shader offscreen",
            )
            t.texture = Some((tex, pw, ph))
            tex
          }
        }
        let view = texture.create_view()
        draw_into(g, p, t, view)
        view.release()
        let pixels = texture.read_rgba8()
        ignore(self.host.set_contents_rgba8(pw, ph, pixels, premultiplied=true))
      }
    }
  })
  if error is Some(e) {
    self.fail(e)
  }
}
