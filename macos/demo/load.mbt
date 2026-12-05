///|
let fixture_names : Array[String] = [
  "launch", "checkout", "deploy", "nested-spans", "loop-in-span", "composed",
]

///|
let default_scene : String = "core/fixtures/launch.json"

///|
/// Reads a scene from motionir IR JSON, or from a fixture file (which wraps
/// the IR under "scene").
fn load_scene(path : String) -> @core.Scene raise {
  let text = @io.read_text(path)
  if text.is_empty() {
    fail("cannot read \{path}")
  }
  let json = @json.parse(text)
  match json {
    Object(top) if top.contains("samples") => @core.decode_scene(top["scene"])
    _ => @core.decode_scene(json)
  }
}

///|
/// Times listed in a fixture file, if any.
fn fixture_times(path : String) -> Array[Double] {
  let json = @json.parse(@io.read_text(path)) catch { _ => return [] }
  guard json is Object(top) && top.get("samples") is Some(Array(samples)) else {
    return []
  }
  samples.filter_map(s => {
    guard s is Object(map) && map.get("t") is Some(Number(t, ..)) else {
      return None
    }
    Some(t)
  })
}
