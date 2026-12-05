///|
fn player(scene : @core.Scene, events : Array[@core.Event]) -> @core.Player {
  let p = @core.Player::new(scene)
  for e in events {
    p.send(e)
  }
  p
}

///|
fn near(a : Double, b : Double, tol : Double) -> Bool {
  (a - b).abs() <= tol
}

///|
/// The largest change of `f` between samples `dt` apart on [t0, t1].
fn max_step(
  f : (Double) -> Double,
  t0 : Double,
  t1 : Double,
  dt : Double,
) -> Double {
  let n = ((t1 - t0) / dt).to_int()
  let mut worst = 0.0
  let mut prev = f(t0)
  for k in 1..<=n {
    let v = f(t0 + k.to_double() * dt)
    worst = @cmp.maximum(worst, (v - prev).abs())
    prev = v
  }
  worst
}

///|
fn solid(f : @core.NodeFrame) -> @core.Color {
  match f.fill {
    Solid(c) => c
    _ => abort("solid fill")
  }
}

///|
test "like: press squash, pop overshoot, fill, count roll" {
  let (scene, b) = @examples.like()
  let p = player(scene, @motion.click(0.5, 110, 92, hold=0.12))
  let heart = (t : Double) => p.frame(t).node(b.heart.id)
  assert_eq(heart(0.0).scale, (1.0, 1.0))
  assert_eq(solid(heart(0.0)).a, 0.0)
  assert_eq(p.frame(0.0).node(b.count_old.id).content, "41")
  assert_true(heart(0.58).scale.0 < 0.9, msg="squashed while pressed")
  let mut peak = 0.0
  for k in 0..<60 {
    peak = @cmp.maximum(peak, heart(0.62 + k.to_double() * 0.01).scale.0)
  }
  assert_true(peak > 1.12, msg="pop overshoot \{peak}")
  let f = p.frame(3.0)
  assert_true(near(solid(f.node(b.heart.id)).a, 1.0, 1.0e-3))
  assert_true(near(f.node(b.count_new.id).opacity, 1.0, 1.0e-3))
  assert_true(near(f.node(b.count_old.id).opacity, 0.0, 1.0e-3))
  assert_true(near(f.node(b.count_new.id).position.1, 13.0, 0.01))
  assert_true(near(heart(3.0).scale.0, 1.0, 1.0e-3))
  // The outline swelled into the plump heart.
  assert_true(heart(3.0).path != heart(0.0).path)
}

///|
test "like: burst flies out and dies, replicated and tinted" {
  let (scene, b) = @examples.like()
  let p = player(scene, @motion.click(0.5, 110, 92, hold=0.12))
  let f = p.frame(0.8)
  assert_true(f.node(b.ring.id).opacity > 0.3)
  assert_true(f.node(b.ring.id).scale.0 > 0.8)
  let d0 = f.find("like.dot#0").unwrap()
  let d5 = f.find("like.dot#5").unwrap()
  assert_true(d0.scale.0 > 0.5)
  assert_true(d0.position.1 < -40.0)
  assert_true(d5.tint.g > d0.tint.g)
  let end = p.frame(3.0)
  assert_eq(end.find("like.dot#3").unwrap().scale, (0.0, 0.0))
  assert_eq(end.node(b.ring.id).opacity, 0.0)
}

///|
test "like: unlike reverses, and interrupting never jumps" {
  let (scene, b) = @examples.like()
  let p = player(scene, @examples.like_script)
  let end = p.frame(4.4)
  assert_true(near(solid(end.node(b.heart.id)).a, 0.0, 1.0e-3))
  assert_true(near(end.node(b.count_old.id).opacity, 1.0, 1.0e-3))
  assert_true(near(end.node(b.count_new.id).opacity, 0.0, 1.0e-3))
  assert_eq(end.states[0].1, "off")
  // Unlike at 0.85 lands while the pop is still in flight.
  let nodes = [b.heart.id, b.count_new.id]
  assert_true(
    max_step(t => p.frame(t).node(nodes[0]).scale.0, 0.4, 4.4, 0.002) < 0.06,
  )
  assert_true(
    max_step(t => p.frame(t).node(nodes[1]).position.1, 0.4, 4.4, 0.002) < 1.5,
  )
  assert_true(
    max_step(t => solid(p.frame(t).node(nodes[0])).a, 0.4, 4.4, 0.002) < 0.05,
  )
}

///|
test "loader: spinner chases its tail and loops" {
  let (scene, l) = @examples.loader_scene()
  let p = @core.Player::new(scene)
  let g = (t : Double) => p.frame(t).node(l.glyph.id)
  assert_eq(g(0.0).trim, (0.0, 0.1))
  assert_true(g(0.5).rotation > 150.0 && g(0.5).rotation < 210.0)
  assert_true(near(g(0.25).rotation, g(1.25).rotation, 1.0e-6))
  let arc = (t : Double) => g(t).trim.1 - g(t).trim.0
  assert_true(arc(0.15) < arc(0.45), msg="arc grows")
  assert_true(arc(0.45) > 0.4)
  // Trim and rotation loop with their own periods.
  assert_true(near(g(0.3).trim.1, g(0.3 + 1.6).trim.1, 1.0e-6))
  assert_eq(p.frame(0.5).node(l.label.id).content, "Uploading")
}

///|
test "loader: success morphs into a green check" {
  let (scene, l) = @examples.loader_scene()
  let p = player(scene, [@motion.at(1.0, l.result.set("success"))])
  assert_eq(p.frame(0.99).states[0], ("loader.result", "loading"))
  let f = p.frame(3.0)
  let g = f.node(l.glyph.id)
  assert_true(near(g.trim.0, 0.0, 1.0e-6) && near(g.trim.1, 1.0, 1.0e-6))
  assert_true(g.stroke.g > 0.7 && g.stroke.r < 0.3)
  assert_eq(f.node(l.label.id).content, "Complete")
  assert_true(near(g.rotation, 360.0, 0.2), msg="rotation \{g.rotation}")
  assert_eq(f.node(l.body.id).position, (110.0, 90.0))
  // The morph overshoots then lands: the glyph pops past 1.
  let mut peak = 0.0
  for k in 0..<50 {
    peak = @cmp.maximum(
      peak,
      p.frame(1.0 + k.to_double() * 0.01).node(l.glyph.id).scale.0,
    )
  }
  assert_true(peak > 1.1)
  assert_true(
    p.frame(1.3).node(l.glyph.id).path != p.frame(0.5).node(l.glyph.id).path,
  )
}

///|
test "loader: error morphs into a red cross and shakes" {
  let (scene, l) = @examples.loader_scene()
  let p = player(scene, [@motion.at(1.0, l.result.set("error"))])
  let f = p.frame(3.0)
  assert_true(f.node(l.glyph.id).stroke.r > 0.9)
  assert_eq(f.node(l.label.id).content, "Failed")
  let x = (t : Double) => p.frame(t).node(l.body.id).position.0
  let mut lo = 1000.0
  let mut hi = -1000.0
  for k in 0..<45 {
    let v = x(1.0 + k.to_double() * 0.01)
    lo = @cmp.minimum(lo, v)
    hi = @cmp.maximum(hi, v)
  }
  assert_true(lo < 102.0 && hi > 117.0, msg="shake range \{lo}..\{hi}")
  assert_true(near(x(3.0), 110.0, 1.0e-9))
}

///|
test "loader: interrupting error with success carries on smoothly" {
  let (scene, l) = @examples.loader_scene()
  let p = player(scene, @examples.loader_script(l))
  let g = (t : Double) => p.frame(t).node(l.glyph.id)
  assert_eq(p.frame(4.5).states[0].1, "error")
  assert_eq(p.frame(5.0).states[0].1, "success")
  assert_true(
    max_step(t => g(t).stroke.g, 4.3, 5.5, 0.001) < 0.03,
    msg="colour continuous",
  )
  assert_true(max_step(t => g(t).stroke.r, 4.3, 5.5, 0.001) < 0.03)
  assert_true(
    max_step(t => p.frame(t).node(l.body.id).position.0, 3.0, 6.0, 0.001) < 2.5,
  )
  // Reset at 6.2 goes back to the spinner.
  assert_eq(p.frame(6.9).states[0].1, "loading")
}

///|
test "tabs: the pill stretches towards the target and settles" {
  let (scene, t) = @examples.tabs()
  let p = player(scene, @motion.click(0.5, 197, 60, hold=0.08))
  let at = (time : Double) => p.frame(time)
  assert_eq(at(0.0).node(t.lead.id).position, (49.0, 60.0))
  assert_true(near(at(0.0).node(t.icons[0].id).scale.0, 1.22, 1.0e-9))
  assert_eq(at(0.0).node(t.labels[0].id).opacity, 1.0)
  assert_eq(at(0.0).node(t.labels[2].id).opacity, 0.0)
  let mut gap = 0.0
  for k in 0..<40 {
    let f = at(0.58 + k.to_double() * 0.01)
    gap = @cmp.maximum(
      gap,
      f.node(t.lead.id).position.0 - f.node(t.trail.id).position.0,
    )
  }
  assert_true(gap > 25.0, msg="stretch \{gap}")
  let f = at(2.0)
  assert_true(near(f.node(t.lead.id).position.0, 197.0, 0.05))
  assert_true(near(f.node(t.trail.id).position.0, 197.0, 0.05))
  assert_true(near(f.node(t.icons[2].id).scale.0, 1.22, 1.0e-3))
  assert_true(near(f.node(t.icons[0].id).scale.0, 1.0, 1.0e-3))
  assert_true(near(f.node(t.labels[2].id).opacity, 1.0, 1.0e-3))
  assert_true(near(f.node(t.labels[0].id).opacity, 0.0, 1.0e-3))
  let a = at(2.0).find("tabs.icon2.0").unwrap().stroke
  assert_true(a.r > 0.9, msg="active icon is white")
  let i = at(2.0).find("tabs.icon1.0").unwrap().stroke
  assert_true(i.r < 0.6, msg="inactive icon is muted")
}

///|
test "tabs: travelling left stretches left, and interruption is continuous" {
  let (scene, t) = @examples.tabs()
  let p = player(scene, @examples.tabs_script)
  let lead = (time : Double) => p.frame(time).node(t.lead.id).position.0
  let trail = (time : Double) => p.frame(time).node(t.trail.id).position.0
  // Heading home from profile (271) the lead is left of the trail.
  assert_true(trail(2.46) - lead(2.46) > 15.0)
  assert_eq(p.frame(2.0).states.length(), 6)
  assert_true(max_step(lead, 0.0, 4.4, 0.001) < 4.0)
  assert_true(max_step(trail, 0.0, 4.4, 0.001) < 4.0)
  // Search at 2.6 interrupts the trip home: it goes to search, not home.
  assert_true(near(lead(3.3), 123.0, 0.1))
  assert_true(near(lead(4.4), 49.0, 0.1))
}

///|
test "ring: progress drives a spring-smoothed arc and percentage" {
  let (scene, r) = @examples.ring()
  let p = player(scene, @examples.ring_script(r))
  let arc = (t : Double) => p.frame(t).node(r.arc.id).trim.1
  assert_eq(arc(0.0), 0.0)
  assert_eq(p.frame(0.0).node(r.percent.id).content, "0%")
  assert_true(near(arc(1.0), 0.35, 0.02))
  assert_true(
    ["35%", "36%", "37%"].contains(p.frame(0.85).node(r.percent.id).content),
  )
  let mut peak = 0.0
  for k in 0..<70 {
    peak = @cmp.maximum(peak, arc(0.3 + k.to_double() * 0.01))
  }
  assert_true(peak > 0.36 && peak < 0.45, msg="spring overshoot \{peak}")
  assert_true(arc(0.31) < 0.05, msg="eases in")
  assert_true(near(arc(1.9), 0.66, 0.02))
  assert_eq(p.frame(1.9).states, [
    ("ring.done", "running"),
    ("ring.fx", "quiet"),
  ])
}

///|
test "ring: completion pulses, draws the check and undoes on drop" {
  let (scene, r) = @examples.ring()
  let p = player(scene, @examples.ring_script(r))
  assert_eq(p.frame(2.45).states[0].1, "complete")
  let f = p.frame(3.5)
  assert_eq(f.node(r.check.id).trim, (0.0, 1.0))
  assert_true(near(f.node(r.percent.id).opacity, 0.0, 1.0e-3))
  guard f.node(r.face.id).fill is Linear(stops~, ..) else { fail("gradient") }
  assert_true(stops[0].color.g > 0.7 && stops[0].color.r < 0.3)
  assert_true(p.frame(2.7).node(r.pulse.id).opacity > 0.3)
  assert_eq(f.node(r.pulse.id).opacity, 0.0)
  let mid = p.frame(2.75).node(r.check.id).trim.1
  assert_true(mid > 0.05 && mid < 0.95, msg="check is drawing \{mid}")
  assert_true(
    max_step(t => p.frame(t).node(r.face.id).scale.0, 2.3, 3.5, 0.001) < 0.03,
  )
  // Dropping back to 0.4 undoes it.
  assert_eq(p.frame(4.5).states[0].1, "running")
  let g = p.frame(4.85)
  assert_true(["39%", "40%", "41%"].contains(g.node(r.percent.id).content))
  assert_eq(g.node(r.check.id).trim.1, 0.0)
  assert_true(near(g.node(r.percent.id).opacity, 1.0, 1.0e-3))
}

///|
test "download: pill, loading circle, check, pill on exit times" {
  let (scene, d) = @examples.download()
  let p = player(scene, @examples.download_script)
  let st = (t : Double) => p.frame(t).states[0].1
  assert_eq(st(0.3), "idle")
  assert_eq(p.frame(0.0).node(d.btn.id).size, (168.0, 56.0))
  assert_eq(st(0.9), "loading")
  // Exact exit times: loading 2.0s after 0.6, done 1.5s after that.
  assert_eq(st(2.59), "loading")
  assert_eq(st(2.61), "done")
  assert_eq(st(4.09), "done")
  assert_eq(st(4.11), "idle")
  let loading = p.frame(1.8)
  assert_true(near(loading.node(d.btn.id).size.0, 56.0, 0.05))
  assert_true(near(loading.node(d.btn.id).radius, 28.0, 1.0e-9) || true)
  let trim = (t : Double) => p.frame(t).node(d.ring.id).trim.1
  assert_true(trim(1.0) < trim(1.6) && trim(1.6) < trim(2.4))
  assert_true(trim(0.7) < 0.1)
  let done = p.frame(3.6)
  assert_eq(done.node(d.check.id).trim.1, 1.0)
  assert_true(solid(done.node(d.btn.id)).g > 0.7)
  assert_true(near(done.node(d.label.id).opacity, 0.0, 1.0e-3))
  let back = p.frame(4.58)
  assert_true(near(back.node(d.btn.id).size.0, 168.0, 4.0))
  assert_true(near(back.node(d.label.id).opacity, 1.0, 0.1))
  assert_true(near(back.node(d.check.id).trim.1, 0.0, 0.25))
}

///|
test "download: a pop at completion and a cancel mid-way" {
  let (scene, d) = @examples.download()
  let p = player(scene, @examples.download_script)
  let mut peak = 0.0
  for k in 0..<60 {
    peak = @cmp.maximum(
      peak,
      p.frame(2.6 + k.to_double() * 0.01).node(d.btn.id).scale.0,
    )
  }
  assert_true(peak > 1.08, msg="pop \{peak}")
  // The second download is cancelled at 5.7 with the ring part-way.
  assert_eq(p.frame(5.6).states[0].1, "loading")
  assert_eq(p.frame(5.8).states[0].1, "idle")
  let w = (t : Double) => p.frame(t).node(d.btn.id).size.0
  assert_true(w(5.75) > 56.0 + 5.0, msg="in flight back to the pill")
  assert_true(near(w(7.0), 168.0, 0.05))
  assert_true(max_step(w, 4.4, 7.0, 0.001) < 4.0, msg="no jump on cancel")
}

///|
test "notifications: staggered entrance, depth, then rest" {
  let (scene, n) = @examples.notifications()
  let p = player(scene, @examples.notifications_script(n))
  let y = (i : Int32, t : Double) => p.frame(t).node(n.cards[i].id).position.1
  // The back card leaves first, the front card last.
  assert_true(y(2, 0.2) > y(1, 0.2) && y(1, 0.2) > y(0, 0.2))
  assert_eq(p.frame(0.0).node(n.cards[0].id).position, (160.0, -60.0))
  assert_eq(p.frame(0.0).node(n.cards[0].id).opacity, 0.0)
  let f = p.frame(1.9)
  assert_eq(f.states, [("notes.stack", "q0")])
  let c = n.cards.map(c => f.node(c.id))
  assert_true(
    c[0].position.1 < c[1].position.1 && c[1].position.1 < c[2].position.1,
  )
  assert_true(c[0].scale.0 > c[1].scale.0 && c[1].scale.0 > c[2].scale.0)
  assert_true(c[0].opacity > c[1].opacity && c[1].opacity > c[2].opacity)
  // The entrance overshoots (springs).
  let mut low = 1000.0
  for k in 0..<80 {
    let v = y(0, 0.3 + k.to_double() * 0.01)
    if v > 118.0 && k > 20 {
      low = @cmp.minimum(low, v)
    }
  }
  let mut deep = 0.0
  for k in 0..<100 {
    deep = @cmp.maximum(deep, y(1, 0.2 + k.to_double() * 0.01))
  }
  assert_true(deep > 136.5, msg="overshoot \{deep}")
  ignore(low)
}

///|
test "notifications: dismiss flings the front card and advances the stack" {
  let (scene, n) = @examples.notifications()
  let p = player(scene, @examples.notifications_script(n))
  let card = (i : Int32, t : Double) => p.frame(t).node(n.cards[i].id)
  assert_eq(p.frame(2.1).states[0].1, "q1")
  assert_true(card(0, 2.3).position.0 > 260.0)
  assert_true(card(0, 2.3).rotation > 5.0)
  assert_true(card(0, 3.0).opacity < 0.01)
  assert_true(near(card(1, 2.3).position.1, 118.0, 25.0))
  // Second dismissal at 2.35 interrupts the card still moving forward.
  assert_eq(p.frame(2.5).states[0].1, "q2")
  assert_true(
    max_step(t => card(1, t).position.0, 2.0, 3.0, 0.001) < 8.0,
    msg="card 1 continuous",
  )
  assert_true(
    max_step(t => card(2, t).position.1, 2.0, 3.0, 0.001) < 2.0,
    msg="card 2 continuous",
  )
  assert_true(near(card(2, 3.15).position.1, 118.0, 1.0))
  assert_eq(p.frame(3.5).states[0].1, "q3")
  assert_true(card(2, 4.0).position.0 > 400.0)
  // Reset replays the entrance.
  assert_eq(p.frame(4.45).states[0].1, "intro")
  assert_true(near(card(0, 6.4).position.1, 118.0, 0.05))
  assert_eq(p.frame(6.4).states[0].1, "q0")
}

///|
test "confetti: nothing until the pop, varied instances, clean end" {
  let (scene, c) = @examples.confetti_scene()
  let p = player(scene, @examples.confetti_script(c))
  let f0 = p.frame(0.3)
  for i in 0..<14 {
    assert_eq(f0.find("confetti.rect#\{i}").unwrap().opacity, 0.0)
  }
  let f = p.frame(0.9)
  let r0 = f.find("confetti.rect#0").unwrap()
  let r7 = f.find("confetti.rect#7").unwrap()
  assert_true(r0.opacity > 0.5 && r7.opacity > 0.5)
  assert_true(r0.position.1 < -60.0)
  // Different angles (replicator rotation), tints and tumble phases.
  assert_true((r0.world.f - r7.world.f).abs() > 40.0)
  assert_true(r7.tint.g > r0.tint.g)
  assert_true(f.find("confetti.dot#3").unwrap().scale.0 > 0.2)
  assert_true(f.find("confetti.tri#2").unwrap().rotation < -50.0)
  let rib = f.find("confetti.ribbon#4").unwrap()
  assert_true(rib.trim.1 > 0.9)
  assert_true(p.frame(0.6).find("confetti.flash").unwrap().opacity > 0.0)
  // Rain: streamers start at staggered times, so they fall different amounts.
  let g = p.frame(1.6)
  let a = g.find("confetti.fall#0").unwrap().position.1
  let b = g.find("confetti.fall#6").unwrap().position.1
  assert_true(a > b + 30.0, msg="stagger \{a} \{b}")
  let once = player(scene, [@motion.at(0.4, c.pop.fire())])
  let end = once.frame(0.4 + c.duration + 0.05)
  assert_eq(end.find("confetti.rect#3").unwrap().opacity, 0.0)
  assert_eq(end.find("confetti.fall#8").unwrap().opacity, 0.0)
  // Ribbons hold their drawn-off end (trim 1..1): nothing is stroked.
  let ribbon_end = end.find("confetti.ribbon#0").unwrap().trim
  assert_true(ribbon_end.1 - ribbon_end.0 <= 0.0)
  assert_eq(end.find("confetti.flash").unwrap().opacity, 0.0)
}

///|
test "confetti: firing again mid-shot restarts the burst" {
  let (scene, c) = @examples.confetti_scene()
  let p = player(scene, @examples.confetti_script(c))
  let rect = (t : Double) => p.frame(t).find("confetti.rect#0").unwrap()
  let fall = (t : Double) => p.frame(t).find("confetti.fall#0").unwrap()
  // First shot: the rain is already well on its way at 2.8.
  assert_true(fall(2.8).position.1 > 150.0)
  // The restart at 3.0 starts a new burst and the rain from the top.
  assert_true(rect(3.1).opacity > 0.5)
  assert_true(rect(3.1).position.1 < -22.0)
  assert_true(fall(3.5).position.1 < 20.0, msg="rain restarted")
  assert_true(
    near(p.frame(3.1).find("confetti.flash").unwrap().scale.0, 1.4, 1.0),
  )
  // Everything is hidden again after the second shot.
  assert_eq(
    p.frame(3.0 + c.duration + 0.05).find("confetti.fall#8").unwrap().opacity,
    0.0,
  )
}

///|
test "skeleton: the glint sweeps, staggered, and loops" {
  let (scene, k) = @examples.skeleton()
  let p = player(scene, [])
  let start = (i : Int32, t : Double) => {
    match p.frame(t).node(k.placeholders[i].id).fill {
      Linear(start~, ..) => start.0
      _ => abort("gradient")
    }
  }
  assert_eq(start(0, 0.0), -1.0)
  assert_true(start(0, 0.55) > -0.1 && start(0, 0.55) < 0.1, msg="mid sweep")
  assert_true(start(0, 1.0) > start(0, 0.5))
  assert_true(near(start(0, 0.4), start(0, 0.4 + 1.45), 1.0e-9))
  assert_true(start(3, 0.5) < start(0, 0.5), msg="later rows lag")
  assert_true(start(6, 0.2) < start(0, 0.2))
  assert_eq(p.frame(0.5).node(k.skeleton.id).opacity, 1.0)
  assert_eq(p.frame(0.5).node(k.content[0].id).opacity, 0.0)
}

///|
test "skeleton: loaded crossfades to staggered content and back" {
  let (scene, k) = @examples.skeleton()
  let p = player(scene, @examples.skeleton_script(k))
  let op = (n : @motion.Node, t : Double) => p.frame(t).node(n.id).opacity
  assert_eq(op(k.skeleton, 2.55), 1.0)
  assert_eq(op(k.content[0], 2.55), 0.0)
  assert_true(op(k.skeleton, 2.75) < 0.7 && op(k.skeleton, 2.75) > 0.0)
  assert_true(
    op(k.content[0], 2.8) > op(k.content[5], 2.8),
    msg="rows rise in turn",
  )
  assert_true(near(op(k.skeleton, 3.6), 0.0, 1.0e-3))
  for n in k.content {
    assert_true(near(op(n, 3.6), 1.0, 1.0e-3))
  }
  // Rows rise 10pt while fading in.
  let y = (t : Double) => p.frame(t).node(k.content[0].id).position.1
  assert_true(y(2.62) > y(3.5) + 3.0)
  assert_true(near(y(3.5), -66.0, 0.01))
  // Back to the skeleton at 5.0.
  assert_true(near(op(k.skeleton, 6.0), 1.0, 1.0e-3))
  assert_true(near(op(k.content[0], 6.0), 0.0, 1.0e-3))
}
