///|
/// Container time of scene time 0. Non-zero so Core Animation never reads an
/// animation's `beginTime` of 0 as "now".
pub let origin : Double = 1000.0

///|
priv enum Handle {
  Plain(@QuartzCore.CALayer)
  Shape(@QuartzCore.CAShapeLayer)
  Words(@QuartzCore.CATextLayer)
}

///|
fn Handle::layer(self : Handle) -> @QuartzCore.CALayer {
  match self {
    Plain(l) => l
    Shape(s) => s.as_calayer()
    Words(t) => t.as_calayer()
  }
}

///|
/// The scene as a layer tree. `container` has flipped geometry (y down, as on
/// a canvas) and owns the scene clock.
pub struct Stage {
  scene : @core.Scene
  container : @QuartzCore.CALayer
  priv handles : Map[String, Handle]
  priv animated : Map[String, Array[@lower.Channel]]
}

///|
fn font_weight(css : Double) -> Double {
  let table = [
    (100.0, -0.8),
    (200.0, -0.6),
    (300.0, -0.4),
    (400.0, 0.0),
    (500.0, 0.23),
    (600.0, 0.3),
    (700.0, 0.4),
    (800.0, 0.56),
    (900.0, 0.62),
  ]
  let mut best = table[3]
  for entry in table {
    if (entry.0 - css).abs() < (best.0 - css).abs() {
      best = entry
    }
  }
  best.1
}

///|
fn make_handle(node : @core.Node, scale : Double, width : Double) -> Handle {
  let handle = match node {
    Rect | Ellipse => Shape(@QuartzCore.CAShapeLayer::new())
    Path(points, closed) => {
      let shape = @QuartzCore.CAShapeLayer::new()
      polyline_path(points, closed).with_raw(p => {
        shape.set_path(Some(p.as_cgpath()))
      })
      Shape(shape)
    }
    Text(_, font_size, weight) => {
      let text = @QuartzCore.CATextLayer::new()
      let font = @AppKit.NSFont::system_font_of_size_weight(
        font_size,
        font_weight(weight),
      )
      @Objc2Runtime.msg_send_void_id(
        text.as_object(),
        @Objc2Runtime.sel_register(b"setFont:"),
        font.as_object(),
      )
      text.set_font_size(font_size)
      text.set_wrapped(false)
      match @QuartzCore.k_ca_alignment_center() {
        Some(mode) => text.set_alignment_mode(mode)
        None => ()
      }
      Words(text)
    }
    Group(_) | Image(_) | Hole => Plain(@QuartzCore.CALayer::new())
  }
  let layer = handle.layer()
  // Canvas draws text centred on the origin whatever its size, so a text
  // layer gets a fixed box wide enough for any line instead of its size.
  let (w, h) = match node {
    Text(_, font_size, _) => (width * 2.0, font_size * 1.25)
    _ => (0.0, 0.0)
  }
  layer.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
  layer.set_allows_group_opacity(false)
  layer.set_contents_scale(scale)
  handle
}

///|
/// Builds the layer tree and sets every layer to the scene at time 0.
pub fn Stage::new(scene : @core.Scene, scale~ : Double = 2.0) -> Stage {
  let container = @QuartzCore.CALayer::new()
  container.set_geometry_flipped(true)
  container.set_anchor_point(@CoreFoundation.CGPoint::new(0.0, 0.0))
  container.set_bounds(
    @CoreFoundation.CGRect::new(0.0, 0.0, scene.size.0, scene.size.1),
  )
  let handles = Map([])
  fn visit(id : String, parent : @QuartzCore.CALayer) {
    guard scene.nodes.get(id) is Some(node) else { return }
    let handle = make_handle(node, scale, scene.size.0)
    handles[id] = handle
    parent.add_sublayer(handle.layer())
    if node is Group(children) {
      for child in children {
        visit(child, handle.layer())
      }
    }
  }

  @QuartzCore.CATransaction::begin()
  @QuartzCore.CATransaction::set_disable_actions(true)
  visit(scene.root, container)
  let stage = { scene, container, handles, animated: Map([]), }
  stage.show(@core.frame(scene, 0.0))
  @QuartzCore.CATransaction::commit()
  stage
}

///|
fn Stage::is_animated(
  self : Stage,
  id : String,
  channel : @lower.Channel,
) -> Bool {
  match self.animated.get(id) {
    Some(list) => list.contains(channel)
    None => false
  }
}

///|
/// Sets every layer's model values to `frame`. Call inside a transaction
/// with actions disabled (the sampler does).
pub fn Stage::show(self : Stage, frame : @core.Frame) -> Unit {
  for id in frame.order {
    guard self.handles.get(id) is Some(handle) else { continue }
    let node = self.scene.nodes[id]
    let layer = handle.layer()
    let mut rotation = 0.0
    let mut sx = 1.0
    let mut sy = 1.0
    let mut width = 0.0
    for entry in @lower.expected(self.scene, frame, id) {
      match (entry.0, entry.1) {
        (Position, Point(x, y)) =>
          layer.set_position(@CoreFoundation.CGPoint::new(x, y))
        (Rotation, Scalar(r)) => rotation = r
        (ScaleX, Scalar(x)) => sx = x
        (ScaleY, Scalar(y)) => sy = y
        (Opacity, Scalar(o)) => layer.set_opacity(o)
        (Hidden, Flag(h)) => layer.set_hidden(h)
        (Bounds, Point(w, h)) =>
          layer.set_bounds(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
        (Outline, Shape(g)) =>
          if handle is Shape(shape) {
            outline_path(g).with_raw(p => shape.set_path(Some(p.as_cgpath())))
          }
        (Fill, Rgba(r, g, b, a)) =>
          match (handle, node) {
            (Shape(shape), Path(_, false)) => shape.set_fill_color(None)
            (Shape(shape), _) =>
              cg_color(r, g, b, a).with_raw(c => shape.set_fill_color(Some(c)))
            (Words(text), _) =>
              cg_color(r, g, b, a).with_raw(c => {
                text.set_foreground_color(Some(c))
              })
            _ => ()
          }
        (LineWidth, Scalar(w)) => {
          width = w
          if handle is Shape(shape) {
            shape.set_line_width(w)
          }
        }
        (Stroke, Rgba(r, g, b, a)) =>
          if handle is Shape(shape) {
            // Core Graphics strokes a zero width as a hairline; canvas draws nothing.
            if width <= 0.0 &&
              !self.is_animated(id, LineWidth) &&
              !self.is_animated(id, Stroke) {
              shape.set_stroke_color(None)
            } else {
              cg_color(r, g, b, a).with_raw(c => shape.set_stroke_color(Some(c)))
            }
          }
        (Words, Text(s)) =>
          if handle is Words(text) {
            text.set_string(Some(ns(s).as_nsobject()))
          }
        _ => ()
      }
    }
    let (cos, sin) = (@math.cos(rotation), @math.sin(rotation))
    layer.set_transform({
      ..@QuartzCore.CATransform3D::identity(),
      m11: cos * sx,
      m12: sin * sx,
      m21: -sin * sy,
      m22: cos * sy,
    })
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
