///|
/// Handles of the skeleton, for tests.
pub struct Skeleton {
  placeholders : Array[@motion.Node]
  skeleton : @motion.Node
  content : Array[@motion.Node]
  loaded : @motion.BoolInput
}

///|
fn shimmer(from : Double, to : Double) -> @motion.Paint {
  let base = @motion.hex(0x232A38)
  let glint = @motion.hex(0x3A4560)
  @motion.linear(
    [(0.0, base), (0.5, glint), (1.0, base)],
    start=(from, 0.0),
    end=(to, 0.0),
  )
}

///|
/// Placeholder rows with a gradient glint sweeping across each, staggered
/// down the card so the light travels diagonally. Setting `loaded`
/// crossfades the skeleton out while the real content rises in row by row.
pub fn skeleton_card(
  s : @motion.Builder,
  at~ : (Double, Double),
  name~ : String = "skeleton",
) -> Skeleton {
  let rest = shimmer(-1.0, 0.0)
  let skeleton = s.group(name="\{name}.skeleton", at~)
  let placeholders = []
  let row = (
    n : String,
    size : (Double, Double),
    radius : Double,
    pos : (Double, Double),
  ) => {
    let r = s.rect(
      name="\{name}.\{n}",
      parent=skeleton,
      size~,
      radius~,
      at=pos,
      fill=rest,
    )
    placeholders.push(r)
    r
  }
  // Positions are centres in the card's space (the group origin is its centre).
  ignore(row("avatar", (48.0, 48.0), 24.0, (-88.0, -66.0)))
  ignore(row("title", (130.0, 13.0), 6.5, (3.0, -76.0)))
  ignore(row("subtitle", (84.0, 10.0), 5.0, (-20.0, -56.0)))
  ignore(row("line0", (232.0, 11.0), 5.5, (0.0, -14.0)))
  ignore(row("line1", (232.0, 11.0), 5.5, (0.0, 6.0)))
  ignore(row("line2", (150.0, 11.0), 5.5, (-41.0, 26.0)))
  ignore(row("image", (232.0, 64.0), 12.0, (0.0, 78.0)))
  // Real content, hidden until loaded.
  let real = s.group(name="\{name}.content", at~)
  let content = []
  let rests = []
  let item = (node : @motion.Node, pos : (Double, Double)) => {
    content.push(node)
    rests.push(pos)
  }
  let avatar = s.circle(
    name="\{name}.real_avatar",
    parent=real,
    radius=24.0,
    at=(-88.0, -66.0),
    fill=@motion.linear(
      [(0.0, @motion.hex(0xFF9F0A)), (1.0, pal_red)],
      start=(0.0, 0.0),
      end=(1.0, 1.0),
    ),
    opacity=0.0,
  )
  item(avatar, (-88.0, -66.0))
  let text = (
    n : String,
    str : String,
    size : Double,
    weight : Double,
    color : @motion.Color,
    pos : (Double, Double),
    w : Double,
  ) => {
    let t = s.text(
      str,
      name="\{name}.\{n}",
      parent=real,
      size~,
      weight~,
      color~,
      at=pos,
      box=(w, size + 6.0),
      align=Left,
      opacity=0.0,
    )
    item(t, pos)
  }
  text("real_title", "Aarav Mehta", 15.0, 700.0, pal_snow, (13.0, -76.0), 150.0)
  text(
    "real_sub",
    "Product designer, 2m ago",
    11.5,
    500.0,
    pal_muted,
    (13.0, -56.0),
    150.0,
  )
  text(
    "real_body0",
    "Prototyped the new onboarding flow",
    12.5,
    500.0,
    pal_snow,
    (0.0, -14.0),
    232.0,
  )
  text(
    "real_body1",
    "with springs, trim paths and a",
    12.5,
    500.0,
    pal_snow,
    (0.0, 6.0),
    232.0,
  )
  text(
    "real_body2",
    "state machine. No video.",
    12.5,
    500.0,
    pal_snow,
    (-41.0, 26.0),
    150.0,
  )
  let picture = s.rect(
    name="\{name}.real_image",
    parent=real,
    size=(232.0, 64.0),
    radius=12.0,
    at=(0.0, 78.0),
    fill=@motion.linear(
      [(0.0, @motion.hex(0x0A84FF)), (1.0, pal_violet)],
      start=(0.0, 0.0),
      end=(1.0, 1.0),
    ),
    clip=true,
    opacity=0.0,
  )
  item(picture, (0.0, 78.0))
  s.circle(
    name="\{name}.real_sun",
    parent=picture,
    radius=9.0,
    at=(190.0, 20.0),
    fill=Solid(@motion.hex(0xFFD60A)),
  )
  |> ignore
  s.path(
    @motion.Path::polygon(
      [(0.0, 64.0), (50.0, 28.0), (92.0, 52.0), (140.0, 18.0), (200.0, 64.0)],
      closed=true,
    ),
    name="\{name}.real_hills",
    parent=picture,
    fill=Solid(@motion.hex(0x1B1F5E, alpha=0.55)),
  )
  |> ignore
  let loaded = s.bool("loaded")
  // Glint loop: each row sweeps, with a rest, a little later than the last.
  for i in 0..<placeholders.length() {
    let sweep = @motion.seq([
      placeholders[i].fill.to(
        shimmer(1.0, 2.0),
        from=rest,
        dur=1.1,
        ease=InOutSine,
      ),
      @motion.wait(0.35),
    ])
    s.play(sweep.repeat().delay(0.09 * i.to_double()))
  }
  let swap = s.layer("\{name}.swap")
  let loading = swap.state("loading", set=[skeleton.opacity.set(1.0)])
  let ready = swap.state("ready", set=[skeleton.opacity.set(0.0)])
  swap.transition(loading, ready, when=[loaded.is_true()], dur=0.3, ease=InOut)
  swap.transition(ready, loading, when=[loaded.is_false()], dur=0.3, ease=InOut)
  let reveal = s.layer("\{name}.reveal")
  let hidden = reveal.state("hidden")
  let shown = reveal.state(
    "shown",
    play=@motion.stagger(
      content.mapi((i, n) => {
        let (px, py) = rests[i]
        @motion.par([
          n.opacity.to(1.0, from=0.0, dur=0.35, ease=Out),
          n.position.to((px, py), from=(px, py + 10.0), dur=0.5, ease=OutCubic),
        ])
      }),
      each=0.07,
    ),
  )
  reveal.transition(hidden, shown, when=[loaded.is_true()], dur=0.0)
  reveal.transition(shown, hidden, when=[loaded.is_false()], dur=0.25, ease=Out)
  { placeholders, skeleton, content, loaded, }
}

///|
pub fn skeleton() -> (@motion.Scene, Skeleton) {
  let s = @motion.scene(width=280, height=240, background=pal_bg)
  let k = skeleton_card(s, at=(140.0, 112.0))
  (s.build(), k)
}

///|
/// Loads at 2.6s and goes back to the skeleton at 5.0s.
pub fn skeleton_script(k : Skeleton) -> Array[@motion.Event] {
  [@motion.at(2.6, k.loaded.set(true)), @motion.at(5.0, k.loaded.set(false))]
}

///|
fn skeleton_example() -> Example {
  let (scene, k) = skeleton()
  {
    name: "skeleton-shimmer",
    about: "placeholder rows with a staggered gradient glint loop, crossfading to staggered real content",
    scene,
    script: skeleton_script(k),
    cycle: 6.4,
  }
}
