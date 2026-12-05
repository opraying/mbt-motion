///|
pub struct GlassCard {
  card : @motion.Node
  glass : @motion.ShaderNode
  ripple : @motion.ShaderNode
  tap : @motion.TriggerInput
  hovered : @motion.BoolInput
}

///|
/// A frosted glass card over a drifting mesh gradient, with film grain on
/// top. Pressing the card fires `tap`: a ripple spreads from a point on
/// the card (masked to its rounded shape) while the card dips and springs back.
/// Hovering brightens the glass rim through the state machine.
pub fn glass_card() -> (@motion.Scene, GlassCard) {
  let (w, h) = (320.0, 220.0)
  let s = @motion.scene(width=w, height=h, background=@motion.hex(0x1C1C1E))
  let mesh = @motion.gradient_mesh()
  ignore(
    s.shader(
      name="backdrop",
      size=(w, h),
      at=(w / 2, h / 2),
      program=mesh.program,
      uniforms=mesh.uniforms,
    ),
  )
  let card = s.group(name="card", at=(160, 110))
  let frosted = @motion.frost(radius=24, frost=0.6)
  let glass = s.shader(
    name="glass",
    parent=card,
    size=(240, 150),
    program=frosted.program,
    uniforms=frosted.uniforms,
    shadow=@motion.shadow(opacity=0.25, radius=18, y=8),
  )
  let wave = @motion.ripple(
    center=(0.3, 0.45),
    color=@motion.hex(0xFFFFFF, alpha=0.9),
  )
  let ripple = s.shader(
    name="ripple",
    parent=card,
    size=(240, 150),
    program=wave.program,
    uniforms=wave.uniforms,
  )
  let shape = s.rect(
    name="ripple.mask",
    size=(240, 150),
    radius=24,
    at=(120, 75),
    fill=@motion.solid(0xFFFFFF),
  )
  s.mask(ripple.node, shape)
  ignore(
    s.text(
      "Tap to send",
      name="label",
      parent=card,
      size=17,
      weight=600,
      color=@motion.hex(0xFFFFFF),
      at=(0, 0),
      box=(200, 24),
    ),
  )
  let grain = @motion.film_grain(amount=0.07)
  ignore(
    s.shader(
      name="grain",
      size=(w, h),
      at=(w / 2, h / 2),
      program=grain.program,
      uniforms=grain.uniforms,
    ),
  )
  let tap = s.trigger("tap")
  let hovered = s.bool("hovered")
  s.listen(glass.node, Down, [tap.fire()])
  s.listen(glass.node, Enter, [hovered.set(true)])
  s.listen(glass.node, Leave, [hovered.set(false)])
  s.on_fire(tap, ripple.num("progress").to(1, from=0, dur=1.1, ease=Out))
  s.on_fire(
    tap,
    @motion.seq([
      card.scale.to(0.96, dur=0.1, ease=Out),
      card.scale.to(1, dur=0.6, ease=@motion.spring(duration=0.45, bounce=0.4)),
    ]),
  )
  let rim = s.layer("rim")
  let calm = rim.state("calm")
  let lit = rim.state("lit", set=[
    glass.num("highlight").set(1.4),
    glass.color("tint").set(@motion.Color::rgba(1, 1, 1, a=0.32)),
  ])
  rim.transition(calm, lit, when=[hovered.is_true()], dur=0.25)
  rim.transition(lit, calm, when=[hovered.is_false()], dur=0.4)
  (s.build(), { card, glass, ripple, tap, hovered, })
}

///|
fn glass_card_example() -> Example {
  {
    name: "glass-card",
    about: "frosted glass shader card on a mesh gradient; press ripples, hover lights the rim",
    scene: glass_card().0,
    script: [
      @motion.hover(0.3, 160, 110),
      ..@motion.click(0.6, 120, 100),
      ..@motion.click(1.9, 200, 120),
      @motion.hover(3.0, 10, 10),
    ],
    cycle: 3.6,
  }
}
