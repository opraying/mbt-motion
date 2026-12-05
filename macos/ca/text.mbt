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
/// The font a text style draws with: the named family, else the system font
/// at the style's weight.
pub fn make_font(style : @core.TextStyle) -> @AppKit.NSFont {
  match
    (if style.font.is_empty() {
      None
    } else {
      @AppKit.NSFont::font_with_name_size(style.font, style.size)
    }) {
    Some(f) => f
    None =>
      @AppKit.NSFont::system_font_of_size_weight(
        style.size,
        font_weight(style.weight),
      )
  }
}

///|
/// Text measured by CoreText with the same font the stage draws with.
/// Results are cached per style and content.
pub struct CoreTextMeasure {
  priv cache : Map[String, @core.TextMetrics]
}

///|
pub fn CoreTextMeasure::new() -> CoreTextMeasure {
  { cache: Map([]), }
}

///|
pub fn CoreTextMeasure::measure(
  self : CoreTextMeasure,
  content : String,
  style : @core.TextStyle,
) -> @core.TextMetrics {
  let key = "\{style.font}|\{style.size}|\{style.weight}|\{content}"
  if self.cache.get(key) is Some(m) {
    return m
  }
  let font = @Objc2Runtime.bridge_to_cf(make_font(style))
  let m = font.with_raw(cf => {
    @CoreText.ct_measure_line(@CoreText.CTFont::from_cftype(cf), content)
  })
  let metrics : @core.TextMetrics = {
    width: m.width,
    ascent: m.ascent,
    descent: m.descent + m.leading,
  }
  self.cache[key] = metrics
  metrics
}

///|
pub impl @core.Measure for CoreTextMeasure with fn text(self, content, style) {
  self.measure(content, style)
}
