///|
test "built-in effects compile to Metal pipelines" {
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
    match pipeline(g, shader, @Metal.MTLPixelFormat::rgba8_unorm(), "test") {
      Ok(_) => ()
      Err(e) => fail("\{e}\n\{msl_program(shader)}")
    }
  }
  let broken : @core.Shader = { source: "float4 shade(", uniforms: [], }
  assert_true(
    pipeline(g, broken, @Metal.MTLPixelFormat::rgba8_unorm(), "test") is Err(_),
  )
}

///|
test "uniform bytes round-trip at single precision" {
  let block = [0.1, 2.5, 240.0, 150.0, 1.0e-3]
  let back = unpack(pack(block))
  for i, x in block {
    assert_true((back[i] - x).abs() <= x.abs() * 1.0e-7)
  }
}
