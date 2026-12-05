///|
test "built-in effects compile to WebGPU pipelines" {
  guard gpu() is Some(g) else { return }
  let effects = [
    @motion.noise_glow(),
    @motion.frost(),
    @motion.ripple(),
    @motion.gradient_mesh(),
    @motion.film_grain(),
  ]
  for fx in effects {
    let shader : @core.Shader = { source: fx.source, uniforms: fx.uniforms, }
    match program(g, shader, RGBA8Unorm) {
      Ok(_) => ()
      Err(e) => fail("\{e}\n\{wgsl_program(shader)}")
    }
  }
  let broken : @core.Shader = { source: "fn shade(", uniforms: [], }
  assert_true(program(g, broken, RGBA8Unorm) is Err(_))
}

///|
test "a live shader node presents to its CAMetalLayer surface" {
  guard gpu() is Some(_) else { return }
  let s = @motion.scene(width=100, height=100)
  let fx = @motion.ripple()
  let r = s.shader(
    size=(40, 30),
    at=(50, 50),
    source=fx.source,
    uniforms=fx.uniforms,
  )
  let scene = s.build()
  let n = @core.Player::new(scene).frame(0.5).node(r.node.id)
  guard n.kind is Shader(shader) else { fail("not a shader") }
  let view = ShaderView::new(shader, @QuartzCore.CALayer::new(), 2.0, false)
  view.draw(n)
  view.draw(n)
  assert_eq(view.error, None)
  let want = n.uniform_block()
  assert_eq(view.sent.length(), want.length())
  for i, x in want {
    assert_true((view.sent[i] - x).abs() <= x.abs() * 1.0e-7)
  }
  guard view.metal is Some(m) else { fail("no metal layer") }
  let size = m.drawable_size()
  assert_eq((size.width, size.height), (80.0, 60.0))
  assert_true(m.device() is Some(_))
}

///|
test "uniform bytes round-trip at single precision" {
  let block = [0.1, 2.5, 240.0, 150.0, 1.0e-3]
  let back = unpack(pack(block))
  for i, x in block {
    assert_true((back[i] - x).abs() <= x.abs() * 1.0e-7)
  }
}
