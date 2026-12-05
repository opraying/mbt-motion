///|
fn ns(s : String) -> @Foundation.NSString {
  @Foundation.NSString::of(s)
}

///|
fn cf_object(value : @Objc2Runtime.CFType) -> @Foundation.NSObject {
  match @Objc2Runtime.bridge_from_cf(value) {
    Some(obj) => obj
    None => abort("bridge CF value")
  }
}

///|
pub fn cg_color(
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> @Objc2Runtime.CFRetained[@CoreGraphics.CGColor] {
  match @CoreGraphics.cg_color_create_srgb(r, g, b, a) {
    Some(color) => color
    None => abort("CGColorCreateSRGB")
  }
}

///|
/// RGBA components of a colour, or transparent black for none.
pub fn color_components(
  color : @CoreGraphics.CGColor,
) -> (Double, Double, Double, Double) {
  if @Objc2Runtime.ptr_is_null(color.as_ptr()) {
    return (0.0, 0.0, 0.0, 0.0)
  }
  let n = color.number_of_components().to_int()
  let p = color.components()
  let at = (i : Int32) => p.read_f64(offset=(i * 8).to_int64())
  if n >= 4 {
    (at(0), at(1), at(2), at(3))
  } else if n == 2 {
    (at(0), at(0), at(0), at(1))
  } else {
    (0.0, 0.0, 0.0, 0.0)
  }
}

///|
fn numbers(xs : Array[Double]) -> @Foundation.NSArrayOf[@Foundation.NSNumber] {
  @Foundation.NSArrayOf::from_array(
    xs.map(x => @Foundation.NSNumber::number_with_double(x)),
  )
}

///|
/// A sample as the object Core Animation expects for `channel`.
pub fn sample_object(
  channel : @lower.Channel,
  sample : @lower.Sample,
) -> @Foundation.NSObject {
  match sample {
    Scalar(x) => @Foundation.NSNumber::number_with_double(x).as_nsobject()
    Flag(b) => @Foundation.NSNumber::number_with_bool(b).as_nsobject()
    Point(x, y) =>
      if channel is (Bounds | ShadowOffset) {
        @Foundation.NSValue::value_with_size(@CoreFoundation.CGSize::new(x, y)).as_nsobject()
      } else {
        @Foundation.NSValue::value_with_point(
          @CoreFoundation.CGPoint::new(x, y),
        ).as_nsobject()
      }
    Rgba(r, g, b, a) =>
      cg_color(r, g, b, a).with_raw(c => cf_object(c.as_cftype()))
    Text(s) => ns(s).as_nsobject()
    Shape(geometry) =>
      outline_path(geometry).with_raw(p => cf_object(p.as_cftype()))
    List(xs) => numbers(xs).as_nsarray().as_nsobject()
    Paint(_) => abort("gradients are not animated natively")
  }
}
