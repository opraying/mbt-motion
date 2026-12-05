///|
test "outline geometry is unchanged by element form" {
  let flat = (g : @lower.Geometry) => {
    @ca.outline_path(g).with_raw(p => @ca.path_polyline(p.as_cgpath()))
  }
  let a = flat(RoundRect(80.0, 50.0, 12.0))
  assert_eq(@ca.shape_distance(a, a), 0.0)
  let b = flat(RoundRect(80.0, 50.0, 13.0))
  let d = @ca.shape_distance(a, b)
  assert_true(d > 0.1 && d < 1.0)
}
