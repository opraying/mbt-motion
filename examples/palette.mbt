///|
let pal_bg : @motion.Color = @motion.hex(0x0F1218)

///|
let pal_panel : @motion.Color = @motion.hex(0x1C2230)

///|
let pal_muted : @motion.Color = @motion.hex(0x7D8594)

///|
let pal_snow : @motion.Color = @motion.hex(0xF4F6FA)

///|
let pal_red : @motion.Color = @motion.hex(0xFF2D55)

///|
let pal_pink : @motion.Color = @motion.hex(0xFF7A9C)

///|
let pal_green : @motion.Color = @motion.hex(0x30D158)

///|
let pal_blue : @motion.Color = @motion.hex(0x0A84FF)

///|
let pal_amber : @motion.Color = @motion.hex(0xFFB340)

///|
let pal_violet : @motion.Color = @motion.hex(0xBF5AF2)

///|
/// Hit regions must not have a clear fill (it is not hittable), so they use
/// an alpha below one 8-bit step.
let hit_fill : @motion.Paint = Solid(@motion.hex(0xFFFFFF, alpha=0.002))

///|
/// A straight segment as a cubic, so line shapes morph into curves.
fn line_cubic(
  p : @motion.Path,
  from : (Double, Double),
  to : (Double, Double),
) -> @motion.Path {
  let (x0, y0) = from
  let (x1, y1) = to
  let dx = (x1 - x0) / 3.0
  let dy = (y1 - y0) / 3.0
  p.cubic_to(x0 + dx, y0 + dy, x0 + 2.0 * dx, y0 + 2.0 * dy, x1, y1)
}
