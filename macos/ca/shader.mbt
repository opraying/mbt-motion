///|
/// The Metal device and queue every shader node draws with.
priv struct Gpu {
  device : @Metal.MTLDevice
  queue : @Metal.MTLCommandQueue
  pipelines : Map[String, Result[@Metal.MTLRenderPipelineState, String]]
}

///|
let gpu_state : Ref[Gpu?] = Ref(None)

///|
fn gpu() -> Gpu? {
  if gpu_state.val is Some(g) {
    return Some(g)
  }
  guard @Metal.mtl_create_system_default_device() is Some(device) else {
    return None
  }
  guard device.new_command_queue() is Some(queue) else { return None }
  let g = { device, queue, pipelines: Map([]), }
  gpu_state.val = Some(g)
  Some(g)
}

///|
/// The full Metal program for a shader node: the `Uniforms` struct its
/// uniforms define, the node's source (which defines `shade`), and a
/// full-box quad whose fragment premultiplies `shade`'s straight colour.
pub fn msl_program(shader : @core.Shader) -> String {
  let fields = StringBuilder()
  for u in shader.uniforms {
    let line = match u.init {
      Num(_) => "  float \{u.name};\n  float _pad_\{u.name}[3];\n"
      Vec(_, _) => "  float2 \{u.name};\n  float2 _pad_\{u.name};\n"
      _ => "  float4 \{u.name};\n"
    }
    fields.write_string(line)
  }
  let head =
    #|#include <metal_stdlib>
    #|using namespace metal;
    #|struct Uniforms {
    #|  float time;
    #|  float _pad_time;
    #|  float2 size;
    #|
  let tail =
    #|struct MotionVertex {
    #|  float4 position [[position]];
    #|  float2 uv;
    #|};
    #|vertex MotionVertex motion_vertex(uint vid [[vertex_id]]) {
    #|  float2 p = float2(float(vid & 1), float(vid >> 1));
    #|  MotionVertex out;
    #|  out.position = float4(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0, 1.0);
    #|  out.uv = p;
    #|  return out;
    #|}
    #|fragment float4 motion_fragment(MotionVertex in [[stage_in]],
    #|                                constant Uniforms& u [[buffer(0)]]) {
    #|  float4 c = saturate(shade(in.uv, u));
    #|  return float4(c.rgb * c.a, c.a);
    #|}
    #|
  "\{head}\{fields};\n};\n\{shader.source}\n\{tail}"
}

///|
fn pipeline(
  g : Gpu,
  shader : @core.Shader,
  format : @Metal.MTLPixelFormat,
  key : String,
) -> Result[@Metal.MTLRenderPipelineState, String] {
  let program = msl_program(shader)
  let cache = "\{key}\n\{program}"
  if g.pipelines.get(cache) is Some(p) {
    return p
  }
  let made = try {
    let library = g.device.new_library_with_source(program)
    match
      (
        library.new_function_with_name("motion_vertex"),
        library.new_function_with_name("motion_fragment"),
      ) {
      (Some(v), Some(f)) => {
        let desc = @Metal.MTLRenderPipelineDescriptor::new()
        desc.set_vertex_function(Some(v))
        desc.set_fragment_function(Some(f))
        desc
        .color_attachments()
        .object_at_indexed_subscript(0UL)
        .set_pixel_format(format)
        Ok(g.device.new_render_pipeline_state_with_descriptor(desc))
      }
      _ => Err("shade entry points missing")
    }
  } catch {
    e => Err("\{e}")
  }
  g.pipelines[cache] = made
  made
}

///|
/// A block of float slots as the bytes Metal reads (32-bit, little endian).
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
/// How a shader node reaches the screen: a `CAMetalLayer` sublayer
/// presented each frame (live), or an offscreen texture read back into the
/// node layer's contents (snapshots, where `renderInContext` cannot see
/// Metal layers).
priv struct ShaderView {
  shader : @core.Shader
  host : @QuartzCore.CALayer
  metal : @QuartzCore.CAMetalLayer?
  scale : Double
  /// The uniform block last handed to the GPU, as Metal reads it.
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
  let metal = if offscreen {
    None
  } else {
    let m = @QuartzCore.CAMetalLayer::new()
    if gpu() is Some(g) {
      m.set_device(Some(g.device))
    }
    m.set_pixel_format(@Metal.MTLPixelFormat::bgra8_unorm())
    m.set_framebuffer_only(true)
    m.set_allows_next_drawable_timeout(true)
    let layer = m.as_calayer()
    layer.set_opaque(false)
    layer.set_contents_scale(scale)
    layer.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
    host.add_sublayer(layer)
    Some(m)
  }
  { shader, host, metal, scale, sent: [], error: None, }
}

///|
fn ShaderView::encode(
  self : ShaderView,
  g : Gpu,
  target : @Metal.MTLTexture,
  format : @Metal.MTLPixelFormat,
  key : String,
  bytes : Bytes,
) -> @Metal.MTLCommandBuffer? {
  let state = match pipeline(g, self.shader, format, key) {
    Ok(s) => s
    Err(e) => {
      if self.error is None {
        println("shader: \{e}")
      }
      self.error = Some(e)
      return None
    }
  }
  guard g.queue.command_buffer() is Some(cb) else { return None }
  let pass = @Metal.MTLRenderPassDescriptor::render_pass_descriptor()
  let color = pass.color_attachments().object_at_indexed_subscript(0UL)
  let attachment = color.as_mtlrenderpassattachmentdescriptor()
  attachment.set_texture(Some(target))
  attachment.set_load_action(@Metal.MTLLoadAction::clear())
  attachment.set_store_action(@Metal.MTLStoreAction::store())
  color.set_clear_color((0.0, 0.0, 0.0, 0.0))
  guard cb.render_command_encoder_with_descriptor(pass) is Some(enc) else {
    return None
  }
  enc.set_render_pipeline_state(state)
  enc.set_fragment_bytes(bytes, length=bytes.length().to_uint64(), at_index=0UL)
  enc.draw_primitives_vertex_start(
    @Metal.MTLPrimitiveType::triangle_strip(),
    0UL,
    vertex_count=4UL,
  )
  enc.as_mtlcommandencoder().end_encoding()
  Some(cb)
}

///|
/// Draws the node's shader for frame node `n` at its current size.
fn ShaderView::draw(self : ShaderView, n : @core.NodeFrame) -> Unit {
  let bytes = pack(n.uniform_block())
  self.sent = unpack(bytes)
  let (w, h) = n.size
  let pw = (w * self.scale).ceil().to_int()
  let ph = (h * self.scale).ceil().to_int()
  guard pw > 0 && ph > 0 && gpu() is Some(g) else { return }
  match self.metal {
    Some(m) => {
      m.as_calayer().set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
      m.as_calayer().set_position(@CoreFoundation.CGPoint::new(0.0, 0.0))
      m.set_drawable_size(
        @CoreFoundation.CGSize::new(pw.to_double(), ph.to_double()),
      )
      guard m.next_drawable() is Some(drawable) else { return }
      let format = @Metal.MTLPixelFormat::bgra8_unorm()
      guard self.encode(g, drawable.texture(), format, "bgra", bytes)
        is Some(cb) else {
        return
      }
      cb.present_drawable(drawable.as_mtldrawable())
      cb.commit()
      cb.wait_until_completed()
    }
    None => {
      let format = @Metal.MTLPixelFormat::rgba8_unorm()
      let desc = @Metal.MTLTextureDescriptor::texture2_d_descriptor_with_pixel_format(
        format,
        width=pw.to_uint64(),
        height=ph.to_uint64(),
        mipmapped=false,
      )
      desc.set_usage(@Metal.MTLTextureUsage::render_target())
      desc.set_storage_mode(@Metal.MTLStorageMode::shared())
      guard g.device.new_texture_with_descriptor(desc) is Some(texture) else {
        return
      }
      guard self.encode(g, texture, format, "rgba", bytes) is Some(cb) else {
        return
      }
      cb.commit()
      cb.wait_until_completed()
      let pixels = Bytes::make(pw * ph * 4, b'\x00')
      texture.get_bytes(
        pixels,
        bytes_per_row=(pw * 4).to_uint64(),
        from_region=@Metal.MTLRegion::new_2d(
          0UL,
          0UL,
          pw.to_uint64(),
          ph.to_uint64(),
        ),
        mipmap_level=0UL,
      )
      ignore(self.host.set_contents_rgba8(pw, ph, pixels, premultiplied=true))
    }
  }
}
