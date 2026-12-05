///|
/// Container time of scene time 0. Non-zero so Core Animation never reads an
/// animation's `beginTime` of 0 as "now".
pub let origin : Double = 1000.0

///|
priv enum Handle {
  Plain(@QuartzCore.CALayer)
  Shape(
    @QuartzCore.CAShapeLayer,
    Ref[(@QuartzCore.CAGradientLayer, @QuartzCore.CAShapeLayer)?],
  )
  Words(@QuartzCore.CATextLayer)
  Gpu(@QuartzCore.CALayer, ShaderView)
}

///|
fn Handle::layer(self : Handle) -> @QuartzCore.CALayer {
  match self {
    Plain(l) => l
    Shape(s, _) => s.as_calayer()
    Words(t) => t.as_calayer()
    Gpu(l, _) => l
  }
}

///|
/// The scene as a layer tree, one layer per frame node (replicated copies
/// included). `container` has flipped geometry (y down) and owns the scene
/// clock.
pub struct Stage {
  scene : @core.Scene
  container : @QuartzCore.CALayer
  priv handles : Map[String, Handle]
  priv measure : &@core.Measure
  priv animated : Map[String, Array[@lower.Channel]]
}

///|
fn set_font(text : @QuartzCore.CATextLayer, style : @core.TextStyle) -> Unit {
  let font = make_font(style)
  @Objc2Runtime.msg_send_void_id(
    text.as_object(),
    @Objc2Runtime.sel_register(b"setFont:"),
    font.as_object(),
  )
  text.set_font_size(style.size)
}

///|
fn set_alignment(text : @QuartzCore.CATextLayer, align : @core.Align) -> Unit {
  let mode = match align {
    Left => @QuartzCore.k_ca_alignment_left()
    Center => @QuartzCore.k_ca_alignment_center()
    Right => @QuartzCore.k_ca_alignment_right()
  }
  if mode is Some(m) {
    text.set_alignment_mode(m)
  }
}

///|
fn image_layer(name : String) -> @QuartzCore.CALayer {
  let layer = @QuartzCore.CALayer::new()
  let path = if name.has_suffix(".png") { name } else { "assets/\{name}.png" }
  match
    @AppKit.NSImage::new_with_contents_of_url(
      @Foundation.NSURL::file_url_with_path(path),
    ) {
    Some(image) => layer.set_contents(Some(image.as_nsobject()))
    None => ()
  }
  layer
}

///|
fn make_handle(n : @core.NodeFrame, scale : Double, offscreen : Bool) -> Handle {
  let handle = match n.kind {
    Rect | Ellipse | Path => {
      let shape = @QuartzCore.CAShapeLayer::new()
      let cap = match n.cap {
        Butt => @QuartzCore.k_ca_line_cap_butt()
        Round => @QuartzCore.k_ca_line_cap_round()
        Square => @QuartzCore.k_ca_line_cap_square()
      }
      let join = match n.join {
        Miter => @QuartzCore.k_ca_line_join_miter()
        Round => @QuartzCore.k_ca_line_join_round()
        Bevel => @QuartzCore.k_ca_line_join_bevel()
      }
      if cap is Some(c) {
        shape.set_line_cap(c)
      }
      if join is Some(j) {
        shape.set_line_join(j)
      }
      Shape(shape, Ref(None))
    }
    Text(style) => {
      let text = @QuartzCore.CATextLayer::new()
      set_font(text, style)
      text.set_wrapped(false)
      set_alignment(text, style.align)
      Words(text)
    }
    Image(name) => Plain(image_layer(name))
    Group | Replicator(_) => Plain(@QuartzCore.CALayer::new())
    Shader(shader) => {
      let host = @QuartzCore.CALayer::new()
      Gpu(host, ShaderView::new(shader, host, scale, offscreen))
    }
  }
  let layer = handle.layer()
  layer.set_allows_group_opacity(false)
  layer.set_contents_scale(scale)
  layer.set_masks_to_bounds(n.clip)
  handle
}

///|
/// Builds the layer tree and shows the scene's first frame. Text is placed
/// in its box using `measure` (CoreText by default). Shader nodes present
/// through `CAMetalLayer` sublayers, or with `offscreen` render into their
/// layer's contents (for `renderInContext` snapshots).
pub fn Stage::new(
  scene : @core.Scene,
  scale~ : Double = 2.0,
  offscreen~ : Bool = false,
  measure? : &@core.Measure,
) -> Stage {
  let measure : &@core.Measure = match measure {
    Some(m) => m
    None => CoreTextMeasure::new()
  }
  let container = @QuartzCore.CALayer::new()
  container.set_geometry_flipped(true)
  container.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
  container.set_bounds(
    @CoreFoundation.CGRect::new(0.0, 0.0, scene.size.0, scene.size.1),
  )
  let bg = scene.background
  cg_color(bg.r, bg.g, bg.b, bg.a).with_raw(c => {
    container.set_background_color(Some(c))
  })
  let first = @core.Player::new(scene).frame(0.0)
  let handles = Map([])
  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  for n in first.nodes {
    let handle = make_handle(n, scale, offscreen)
    handles[n.key] = handle
    match (n.mask_of, n.parent) {
      (Some(m), _) =>
        handles[first.nodes[m].key].layer().set_mask(Some(handle.layer()))
      (None, Some(p)) =>
        handles[first.nodes[p].key].layer().add_sublayer(handle.layer())
      (None, None) => container.add_sublayer(handle.layer())
    }
  }
  let stage = { scene, container, handles, measure, animated: Map([]), }
  stage.show(first)
  @QuartzCore.CATransaction::commit()
  stage
}

///|
fn Stage::is_animated(
  self : Stage,
  key : String,
  channel : @lower.Channel,
) -> Bool {
  match self.animated.get(key) {
    Some(list) => list.contains(channel)
    None => false
  }
}

///|
fn gradient_colors(
  paint : @core.Paint,
  tint : @core.Color,
) -> @Foundation.NSArray {
  guard paint is (Linear(stops~, ..) | Radial(stops~, ..)) else {
    return @Foundation.NSArray::from_objects([])
  }
  @Foundation.NSArray::from_objects(
    stops.map(s => {
      let c = s.color
      cg_color(c.r * tint.r, c.g * tint.g, c.b * tint.b, c.a * tint.a).with_raw(x => {
          cf_object(x.as_cftype())
        },
      )
    }),
  )
}

///|
/// Shows a gradient fill under the shape's stroke, masked by its outline,
/// or removes it for a solid fill.
fn show_gradient(
  shape : @QuartzCore.CAShapeLayer,
  slot : Ref[(@QuartzCore.CAGradientLayer, @QuartzCore.CAShapeLayer)?],
  n : @core.NodeFrame,
) -> Unit {
  guard n.fill is (Linear(stops~, ..) | Radial(stops~, ..)) else {
    if slot.val is Some((g, _)) {
      g.as_calayer().remove_from_superlayer()
      slot.val = None
    }
    return
  }
  let (gradient, mask) = match slot.val {
    Some(pair) => pair
    None => {
      let g = @QuartzCore.CAGradientLayer::new()
      let m = @QuartzCore.CAShapeLayer::new()
      g.as_calayer().set_mask(Some(m.as_calayer()))
      g.as_calayer().set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
      shape.as_calayer().insert_sublayer_at_index(g.as_calayer(), 0U)
      slot.val = Some((g, m))
      (g, m)
    }
  }
  let (w, h) = n.size
  gradient.as_calayer().set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
  gradient.as_calayer().set_position(@CoreFoundation.CGPoint::new(0.0, 0.0))
  cg_path(n.path).with_raw(p => mask.set_path(Some(p.as_cgpath())))
  gradient.set_colors(Some(gradient_colors(n.fill, n.tint)))
  gradient.set_locations(Some(numbers(stops.map(s => s.at))))
  match n.fill {
    Linear(start~, end~, ..) => {
      match @QuartzCore.k_ca_gradient_layer_axial() {
        Some(t) => gradient.set_type(t)
        None => ()
      }
      gradient.set_start_point(@CoreFoundation.CGPoint::new(start.0, start.1))
      gradient.set_end_point(@CoreFoundation.CGPoint::new(end.0, end.1))
    }
    Radial(center~, radius~, ..) => {
      match @QuartzCore.k_ca_gradient_layer_radial() {
        Some(t) => gradient.set_type(t)
        None => ()
      }
      gradient.set_start_point(@CoreFoundation.CGPoint::new(center.0, center.1))
      gradient.set_end_point(
        @CoreFoundation.CGPoint::new(center.0 + radius.0, center.1 + radius.1),
      )
    }
    Solid(_) => ()
  }
}

///|
/// Sets every layer's model values to `frame`, except channels animated
/// natively. Call inside a transaction with actions disabled.
pub fn Stage::show(self : Stage, frame : @core.Frame) -> Unit {
  for n in frame.nodes {
    guard self.handles.get(n.key) is Some(handle) else { continue }
    let layer = handle.layer()
    let skip = (c : @lower.Channel) => {
      self.is_animated(n.key, c) || (n.replicated && c is (Position | Anchor))
    }
    let mut width = 0.0
    for entry in @lower.expected(n) {
      let (channel, sample) = entry
      if skip(channel) {
        if channel is LineWidth && sample is Scalar(w) {
          width = w
        }
        continue
      }
      match (channel, sample) {
        (Position, Point(x, y)) =>
          layer.set_position(@CoreFoundation.CGPoint::new(x, y))
        (Anchor, Point(x, y)) =>
          layer.set_anchor_point(@CoreFoundation.CGPoint::new(x, y))
        (Opacity, Scalar(o)) => layer.set_opacity(o)
        (Hidden, Flag(h)) => layer.set_hidden(h)
        (Bounds, Point(w, h)) =>
          layer.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
        (ShadowColor, Rgba(r, g, b, a)) =>
          cg_color(r, g, b, a).with_raw(c => layer.set_shadow_color(Some(c)))
        (ShadowOpacity, Scalar(x)) => layer.set_shadow_opacity(x)
        (ShadowRadius, Scalar(x)) => layer.set_shadow_radius(x)
        (ShadowOffset, Point(x, y)) =>
          layer.set_shadow_offset(@CoreFoundation.CGSize::new(x, y))
        (Outline, Shape(g)) =>
          if handle is Shape(shape, _) {
            outline_path(g).with_raw(p => shape.set_path(Some(p.as_cgpath())))
          }
        (Fill, Rgba(r, g, b, a)) =>
          match handle {
            Shape(shape, _) =>
              if n.fill is Solid(_) {
                cg_color(r, g, b, a).with_raw(c => shape.set_fill_color(Some(c)))
              } else {
                shape.set_fill_color(None)
              }
            Words(text) =>
              cg_color(r, g, b, a).with_raw(c => {
                text.set_foreground_color(Some(c))
              })
            _ => ()
          }
        (Gradient, Paint(_)) =>
          if handle is Shape(shape, slot) {
            show_gradient(shape, slot, n)
          }
        (LineWidth, Scalar(w)) => {
          width = w
          if handle is Shape(shape, _) {
            shape.set_line_width(w)
          }
        }
        (Stroke, Rgba(r, g, b, a)) =>
          if handle is Shape(shape, _) {
            // Core Graphics strokes a zero width as a hairline; draw nothing.
            if width <= 0.0 && !skip(LineWidth) {
              shape.set_stroke_color(None)
            } else {
              cg_color(r, g, b, a).with_raw(c => shape.set_stroke_color(Some(c)))
            }
          }
        (StrokeStart, Scalar(x)) =>
          if handle is Shape(shape, _) {
            shape.set_stroke_start(x)
          }
        (StrokeEnd, Scalar(x)) =>
          if handle is Shape(shape, _) {
            shape.set_stroke_end(x)
          }
        (Dashes, List(xs)) =>
          if handle is Shape(shape, _) {
            shape.set_line_dash_pattern(
              if xs.is_empty() {
                None
              } else {
                Some(numbers(xs))
              },
            )
          }
        (DashPhase, Scalar(x)) =>
          if handle is Shape(shape, _) {
            shape.set_line_dash_phase(x)
          }
        (Words, Text(s)) =>
          if handle is Words(text) {
            text.set_string(Some(ns(s).as_nsobject()))
          }
        _ => ()
      }
    }
    if handle is Gpu(_, view) {
      view.draw(n)
    }
    if handle is Words(text) && n.kind is Text(style) {
      // The line is placed from its measured size: left-aligned and shifted
      // by the bounds origin, unless native content animation changes the
      // string behind our back (then CoreText aligns horizontally).
      let (x, y) = @core.text_origin(self.measure, n.content, style, n.size)
      let own = !skip(Words)
      set_alignment(text, if own { Left } else { style.align })
      layer.set_bounds(
        @CoreFoundation.CGRect::new(
          if own {
            -x
          } else {
            0.0
          },
          -y,
          n.size.0,
          n.size.1,
        ),
      )
    }
    if n.clip && n.kind is Rect {
      layer.set_corner_radius(@core.clamp_radius(n.size.0, n.size.1, n.radius))
    }
    if n.replicated {
      // A copy's placement includes the replicator's instance transform:
      // put the whole local matrix in the layer transform.
      let m = n.matrix
      layer.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
      layer.set_position(@CoreFoundation.CGPoint::new(0.0, 0.0))
      layer.set_transform({
        ..@QuartzCore.CATransform3D::identity(),
        m11: m.a,
        m12: m.b,
        m21: m.c,
        m22: m.d,
        m41: m.e,
        m42: m.f,
      })
    } else if !(skip(Rotation) || skip(ScaleX) || skip(ScaleY)) {
      let r = n.rotation * @math.PI / 180.0
      let (cos, sin) = (@math.cos(r), @math.sin(r))
      let (sx, sy) = n.scale
      layer.set_transform({
        ..@QuartzCore.CATransform3D::identity(),
        m11: cos * sx,
        m12: sin * sx,
        m21: -sin * sy,
        m22: cos * sy,
      })
    }
  }
}

///|
/// Runs the scene clock from scene time `from` at real speed.
pub fn Stage::play(self : Stage, from~ : Double = 0.0) -> Unit {
  let now = @QuartzCore.ca_current_media_time()
  let parent = match self.container.superlayer() {
    Some(p) => p.convert_time_from_layer(now)
    None => now
  }
  let timing = self.container.as_camediatiming()
  timing.set_speed(1.0)
  timing.set_begin_time(parent)
  timing.set_time_offset(origin + from)
}

///|
/// Freezes the scene clock at scene time `t`.
pub fn Stage::seek(self : Stage, t : Double) -> Unit {
  let timing = self.container.as_camediatiming()
  timing.set_speed(0.0)
  timing.set_begin_time(0.0)
  timing.set_time_offset(origin + t)
}
