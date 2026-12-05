///|
/// Renders the example at scene time `at` (after its script up to then)
/// into a PNG without any window: the sampler sets every layer's model
/// values and the tree is drawn with `renderInContext` into a bitmap.
fn snapshot(
  example : @examples.Example,
  at : Double,
  out : String,
  scale : Double,
) -> Int32 {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::prohibited(),
    ),
  )
  let scene = example.scene
  let player = @core.Player::new(scene)
  for e in example.script {
    if e.at <= at {
      player.send(e)
    }
  }
  let stage = @ca.Stage::new(scene, scale~, offscreen=true)
  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  stage.show(player.frame(at))
  @QuartzCore.CATransaction::commit()
  let w = (scene.size.0 * scale).ceil().to_int()
  let h = (scene.size.1 * scale).ceil().to_int()
  let pixels = Bytes::make(w * h * 4, b'\x00')
  let space = @CoreGraphics.cg_color_space_create_device_rgb()
  let info : @Objc2Runtime.Bitflags[@CoreGraphics.CGBitmapInfo] = @Objc2Runtime.Bitflags::from_bits(
    @CoreGraphics.kCGImageAlphaPremultipliedLast.to_int64(),
  )
  let made = match space {
    Some(cs) =>
      cs.with_raw(cs => {
        @CoreGraphics.cg_bitmap_context_create(
          pixels,
          w.to_uint64(),
          h.to_uint64(),
          8UL,
          (w * 4).to_uint64(),
          Some(cs),
          info,
        )
      })
    None => None
  }
  guard made is Some(context) else {
    println("snapshot: cannot create a bitmap context")
    return 1
  }
  let ok = context.with_raw(ctx => {
    // Layer space is y-down (flipped container); bitmap space is y-up.
    @CoreGraphics.cg_context_translate_ctm(Some(ctx), 0.0, h.to_double())
    @CoreGraphics.cg_context_scale_ctm(Some(ctx), scale, -scale)
    stage.container.render_in_context(ctx)
    match @CoreGraphics.cg_bitmap_context_create_image(Some(ctx)) {
      Some(image) =>
        image.with_raw(img => {
          let rep = @AppKit.NSBitmapImageRep::new_with_cg_image(img)
          match
            rep.representation_using_type(
              @AppKit.NSBitmapImageFileType::png(),
              properties=@Foundation.NSDictionary::new(),
            ) {
            Some(data) =>
              data.write_to_url_atomically(
                @Foundation.NSURL::file_url_with_path(out),
                true,
              )
            None => false
          }
        })
      None => false
    }
  })
  if ok {
    println("snapshot: \{out} (\{example.name} at t=\{at}, \{w}x\{h})")
    0
  } else {
    println("snapshot: could not write \{out}")
    1
  }
}
