///|
/// Handles of the notification stack, for tests.
pub struct Notifications {
  cards : Array[@motion.Node]
  dismiss : @motion.TriggerInput
  reset : @motion.TriggerInput
  intro : Double
}

///|
/// Resting pose of the card in stack slot `k`: (y, scale, opacity).
fn slot_pose(k : Int32) -> (Double, Double, Double) {
  match k {
    0 => (118.0, 1.0, 1.0)
    1 => (136.0, 0.94, 0.85)
    _ => (151.0, 0.88, 0.6)
  }
}

///|
/// Three cards that drop in from the top on staggered springs (the back
/// one first), then rest as a stack with depth: each slot further back is
/// lower, smaller and dimmer. `dismiss` flings the front card away to the
/// right while the rest spring forward; `reset` replays the entrance.
pub fn notification_stack(
  s : @motion.Builder,
  at~ : (Double, Double),
  name~ : String = "notes",
) -> Notifications {
  let (x, _) = at
  let titles = ["Payment received", "Ada Lovelace", "Build passed"]
  let bodies = [
    "Studio Nine paid invoice #204", "Pushed the new motion spec", "main is green on 4 platforms",
  ]
  let accents = [pal_green, pal_blue, pal_violet]
  let cards = []
  let backs = []
  for i in 0..<3 {
    let card = s.group(
      name="\{name}.card\{i}",
      at=(x, slot_pose(i).0),
      size=(280.0, 72.0),
      z=3 - i,
      shadow=@motion.shadow(opacity=0.45, radius=14.0, y=6.0),
      opacity=0.0,
    )
    let bg = s.rect(
      name="\{name}.bg\{i}",
      parent=card,
      size=(280.0, 72.0),
      radius=18.0,
      at=(140.0, 36.0),
      fill=Solid(pal_panel),
      stroke=@motion.hex(0xFFFFFF, alpha=0.07),
      stroke_width=1.0,
    )
    s.circle(
      name="\{name}.icon\{i}",
      parent=card,
      radius=17.0,
      at=(36.0, 36.0),
      fill=Solid(accents[i]),
    )
    |> ignore
    s.text(
      titles[i],
      name="\{name}.title\{i}",
      parent=card,
      size=14.0,
      weight=700.0,
      color=pal_snow,
      at=(165.0, 27.0),
      box=(190.0, 18.0),
      align=Left,
    )
    |> ignore
    s.text(
      bodies[i],
      name="\{name}.body\{i}",
      parent=card,
      size=12.0,
      weight=500.0,
      color=pal_muted,
      at=(165.0, 47.0),
      box=(190.0, 16.0),
      align=Left,
    )
    |> ignore
    cards.push(card)
    backs.push(bg)
  }
  let dismiss = s.trigger("\{name}.dismiss")
  let reset = s.trigger("\{name}.reset")
  let pose = (q : Int32) => {
    let targets = []
    for i in 0..<3 {
      let k = i - q
      if k < 0 {
        targets.push(cards[i].position.set((x + 330.0, 100.0)))
        targets.push(cards[i].rotation.set(14.0))
        targets.push(cards[i].opacity.set(0.0))
        targets.push(cards[i].scale.set(1.0))
      } else {
        let (y, sc, op) = slot_pose(k)
        targets.push(cards[i].position.set((x, y)))
        targets.push(cards[i].rotation.set(0.0))
        targets.push(cards[i].opacity.set(op))
        targets.push(cards[i].scale.set(sc))
      }
    }
    targets
  }
  let entrance = @motion.par(
    [2, 1, 0].mapi((n, i) => {
      let (y, sc, op) = slot_pose(i)
      @motion.par([
        cards[i].position.to(
          (x, y),
          from=(x, -60.0),
          ease=@motion.spring(duration=0.65, bounce=0.35),
        ),
        cards[i].rotation.to(
          0.0,
          from=-5.0,
          ease=@motion.spring(duration=0.65, bounce=0.2),
        ),
        cards[i].opacity.to(op, from=0.0, dur=0.25, ease=Out),
        cards[i].scale.to(sc, from=sc - 0.06, dur=0.5, ease=OutCubic),
      ]).delay(0.12 * n.to_double())
    }),
  )
  let layer = s.layer("\{name}.stack")
  let intro = layer.state("intro", play=entrance)
  let q = [0, 1, 2, 3].map(k => layer.state("q\{k}", set=pose(k)))
  layer.transition(intro, q[0], after=entrance.duration(), dur=0.05, ease=Out)
  let fling = @motion.spring(duration=0.55, bounce=0.15)
  for k in 0..<3 {
    // The dwell stops one trigger from cascading through every state.
    layer.transition(
      q[k],
      q[k + 1],
      when=[dismiss.fired()],
      after=0.05,
      ease=fling,
    )
  }
  layer.transition(q[3], intro, when=[reset.fired()], dur=0.0)
  s.listen(backs[0], Click, [dismiss.fire()])
  s.listen(backs[1], Click, [dismiss.fire()])
  s.listen(backs[2], Click, [dismiss.fire()])
  { cards, dismiss, reset, intro: entrance.duration(), }
}

///|
pub fn notifications() -> (@motion.Scene, Notifications) {
  let s = @motion.scene(width=320, height=240, background=pal_bg)
  let n = notification_stack(s, at=(160.0, 0.0))
  (s.build(), n)
}

///|
/// Dismisses all three (the second while the first is still flying), then
/// replays the entrance.
pub fn notifications_script(n : Notifications) -> Array[@motion.Event] {
  [
    @motion.at(2.0, n.dismiss.fire()),
    @motion.at(2.35, n.dismiss.fire()),
    @motion.at(3.2, n.dismiss.fire()),
    @motion.at(4.4, n.reset.fire()),
  ]
}

///|
fn notifications_example() -> Example {
  let (scene, n) = notifications()
  {
    name: "notification-stack",
    about: "cards drop in on staggered springs, stack with depth, swipe away on dismiss",
    scene,
    script: notifications_script(n),
    cycle: 6.4,
  }
}
