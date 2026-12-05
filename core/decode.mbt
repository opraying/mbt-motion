///|
/// A scene that does not match motionir's schema. `path` uses motionir's
/// dotted form, e.g. `bindings.hero.offset.keys.1`.
#derive(Debug)
pub(all) suberror DecodeError {
  Invalid(String, String)
}

///|
pub fn DecodeError::message(self : DecodeError) -> String {
  match self {
    Invalid(path, message) =>
      if path.is_empty() {
        message
      } else {
        "\{path}: \{message}"
      }
  }
}

///|
fn invalid(path : String, message : String) -> Unit raise DecodeError {
  raise Invalid(path, message)
}

///|
fn join(path : String, key : String) -> String {
  if path.is_empty() {
    key
  } else {
    "\{path}.\{key}"
  }
}

///|
fn as_object(json : Json, path : String) -> Map[String, Json] raise DecodeError {
  match json {
    Object(map) => map
    _ => raise Invalid(path, "expected an object")
  }
}

///|
fn as_array(json : Json, path : String) -> Array[Json] raise DecodeError {
  match json {
    Array(items) => items
    _ => raise Invalid(path, "expected an array")
  }
}

///|
fn as_number(json : Json, path : String) -> Double raise DecodeError {
  match json {
    Number(n, ..) if !n.is_nan() && !n.is_inf() => n
    _ => raise Invalid(path, "expected a finite number")
  }
}

///|
fn as_string(json : Json, path : String) -> String raise DecodeError {
  match json {
    String(s) => s
    _ => raise Invalid(path, "expected a string")
  }
}

///|
fn as_bool(json : Json, path : String) -> Bool raise DecodeError {
  match json {
    True => true
    False => false
    _ => raise Invalid(path, "expected a boolean")
  }
}

///|
fn field(
  map : Map[String, Json],
  name : String,
  path : String,
) -> Json raise DecodeError {
  match map.get(name) {
    Some(json) => json
    None => raise Invalid(path, "missing field \{name}")
  }
}

///|
fn numbers(
  json : Json,
  count : Int32,
  path : String,
) -> Array[Double] raise DecodeError {
  let items = as_array(json, path)
  if items.length() != count {
    invalid(path, "expected \{count} finite numbers")
  }
  items.mapi((i, item) => as_number(item, join(path, i.to_string())))
}

///|
fn decode_ease(json : Json, path : String) -> Ease raise DecodeError {
  let map = as_object(json, path)
  match as_string(field(map, "kind", path), join(path, "kind")) {
    "linear" => Linear
    "step" => Step
    "cubic" => {
      let x1 = as_number(field(map, "x1", path), join(path, "x1"))
      let y1 = as_number(field(map, "y1", path), join(path, "y1"))
      let x2 = as_number(field(map, "x2", path), join(path, "x2"))
      let y2 = as_number(field(map, "y2", path), join(path, "y2"))
      if x1 < 0.0 || x1 > 1.0 || x2 < 0.0 || x2 > 1.0 {
        invalid(path, "cubic ease x1 and x2 must be within [0, 1]")
      }
      Cubic(x1, y1, x2, y2)
    }
    other => raise Invalid(join(path, "kind"), "unknown ease kind \{other}")
  }
}

///|
fn decode_value(
  property : Property,
  json : Json,
  path : String,
) -> Value raise DecodeError {
  match property {
    Offset | Scale => {
      let v = numbers(json, 2, path)
      Vec(v[0], v[1])
    }
    Size => {
      let v = numbers(json, 2, path)
      if v[0] < 0.0 || v[1] < 0.0 {
        invalid(path, "size components must not be negative")
      }
      Vec(v[0], v[1])
    }
    Fill | StrokeColor => {
      let v = numbers(json, 4, path)
      Color(v[0], v[1], v[2], v[3])
    }
    Visible => Flag(as_bool(json, path))
    Content => Text(as_string(json, path))
    Rotate | Opacity | Radius | StrokeWidth => Num(as_number(json, path))
  }
}

///|
fn decode_binding(
  property : Property,
  json : Json,
  path : String,
) -> Binding raise DecodeError {
  let map = as_object(json, path)
  match as_string(field(map, "kind", path), join(path, "kind")) {
    "const" =>
      Const(
        decode_value(property, field(map, "value", path), join(path, "value")),
      )
    "keys" => {
      let clock = as_string(field(map, "clock", path), join(path, "clock"))
      let items = as_array(field(map, "keys", path), join(path, "keys"))
      if items.is_empty() {
        invalid(path, "keys must not be empty")
      }
      let keys : Array[Key] = []
      for i, item in items {
        let at_path = join(join(path, "keys"), i.to_string())
        let key = as_object(item, at_path)
        let at = as_number(field(key, "at", at_path), join(at_path, "at"))
        if i > 0 && at < keys[i - 1].at {
          invalid(at_path, "keys must be sorted by at")
        }
        let value = decode_value(
          property,
          field(key, "value", at_path),
          join(at_path, "value"),
        )
        let ease = decode_ease(
          field(key, "ease", at_path),
          join(at_path, "ease"),
        )
        keys.push({ at, value, ease, })
      }
      Keys(clock, keys)
    }
    "match" => {
      let input = as_string(field(map, "input", path), join(path, "input"))
      let cases_path = join(path, "cases")
      let cases = Map([])
      for value, each in as_object(field(map, "cases", path), cases_path) {
        cases[value] = decode_binding(property, each, join(cases_path, value))
      }
      let default = match map.get("default") {
        Some(each) =>
          Some(decode_binding(property, each, join(path, "default")))
        None => None
      }
      Match(input, cases, default)
    }
    other => raise Invalid(join(path, "kind"), "unknown binding kind \{other}")
  }
}

///|
fn decode_node(json : Json, path : String) -> Node raise DecodeError {
  let map = as_object(json, path)
  match as_string(field(map, "kind", path), join(path, "kind")) {
    "group" => {
      let children_path = join(path, "children")
      Group(
        as_array(field(map, "children", path), children_path).mapi((i, child) => {
          as_string(child, join(children_path, i.to_string()))
        }),
      )
    }
    "rect" => Rect
    "ellipse" => Ellipse
    "path" => {
      let points_path = join(path, "points")
      let points = as_array(field(map, "points", path), points_path).mapi((
        i,
        point,
      ) => {
        let v = numbers(point, 2, join(points_path, i.to_string()))
        (v[0], v[1])
      })
      Path(points, as_bool(field(map, "closed", path), join(path, "closed")))
    }
    "text" => {
      let font = as_string(field(map, "font", path), join(path, "font"))
      let font_size = as_number(
        field(map, "fontSize", path),
        join(path, "fontSize"),
      )
      if font_size <= 0.0 {
        invalid(path, "fontSize must be a positive finite number")
      }
      let weight = as_number(field(map, "weight", path), join(path, "weight"))
      Text(font, font_size, weight)
    }
    "image" => Image(as_string(field(map, "src", path), join(path, "src")))
    "hole" => Hole
    other => raise Invalid(join(path, "kind"), "unknown node kind \{other}")
  }
}

///|
fn decode_clock(json : Json, path : String) -> Clock raise DecodeError {
  let map = as_object(json, path)
  let parent = as_string(field(map, "parent", path), join(path, "parent"))
  match as_string(field(map, "kind", path), join(path, "kind")) {
    "span" => {
      let start = as_number(field(map, "start", path), join(path, "start"))
      let duration = as_number(
        field(map, "duration", path),
        join(path, "duration"),
      )
      if duration < 0.0 {
        invalid(path, "duration must be a finite number >= 0")
      }
      Span(parent, start, duration)
    }
    "loop" => {
      let period = as_number(field(map, "period", path), join(path, "period"))
      if period <= 0.0 {
        invalid(path, "period must be a finite number > 0")
      }
      Loop(parent, period)
    }
    other => raise Invalid(join(path, "kind"), "unknown clock kind \{other}")
  }
}

///|
fn decode_input(json : Json, path : String) -> Input raise DecodeError {
  let map = as_object(json, path)
  match as_string(field(map, "kind", path), join(path, "kind")) {
    "choice" => {
      let values_path = join(path, "values")
      let values = as_array(field(map, "values", path), values_path).mapi((i, v) => {
        as_string(v, join(values_path, i.to_string()))
      })
      let initial = as_string(
        field(map, "initial", path),
        join(path, "initial"),
      )
      if !values.contains(initial) {
        invalid(path, "initial \{initial} is not one of the values")
      }
      let transition = as_number(
        field(map, "transition", path),
        join(path, "transition"),
      )
      let ease = decode_ease(field(map, "ease", path), join(path, "ease"))
      Choice(values, initial, transition, ease)
    }
    "range" => {
      let min = as_number(field(map, "min", path), join(path, "min"))
      let max = as_number(field(map, "max", path), join(path, "max"))
      let initial = as_number(
        field(map, "initial", path),
        join(path, "initial"),
      )
      if min > max {
        invalid(path, "min must not exceed max")
      }
      Range(min, max, initial)
    }
    other => raise Invalid(join(path, "kind"), "unknown input kind \{other}")
  }
}

///|
/// Parses motionir scene JSON (`encodeScene` output).
pub fn parse_scene(text : StringView) -> Scene raise DecodeError {
  let json = @json.parse(text) catch {
    err => raise Invalid("", "invalid JSON: \{err}")
  }
  decode_scene(json)
}

///|
/// Decodes and validates a scene: references resolve, the node tree is a
/// tree rooted at a group, and every binding fits its property.
pub fn decode_scene(json : Json) -> Scene raise DecodeError {
  let top = as_object(json, "")
  let size = numbers(field(top, "size", ""), 2, "size")
  if size[0] <= 0.0 || size[1] <= 0.0 {
    invalid("size", "size must be two positive finite numbers")
  }
  let duration = as_number(field(top, "duration", ""), "duration")
  if duration < 0.0 {
    invalid("duration", "duration must be a finite number >= 0")
  }
  let root = as_string(field(top, "root", ""), "root")
  let nodes = Map([])
  for id, each in as_object(field(top, "nodes", ""), "nodes") {
    nodes[id] = decode_node(each, join("nodes", id))
  }
  let clocks = Map([])
  for id, each in as_object(field(top, "clocks", ""), "clocks") {
    clocks[id] = decode_clock(each, join("clocks", id))
  }
  let inputs = Map([])
  for id, each in as_object(field(top, "inputs", ""), "inputs") {
    inputs[id] = decode_input(each, join("inputs", id))
  }
  let bindings = Map([])
  for id, each in as_object(field(top, "bindings", ""), "bindings") {
    let path = join("bindings", id)
    if !nodes.contains(id) {
      invalid(path, "binding for unknown node")
    }
    let table = Map([])
    for name, binding in as_object(each, path) {
      match Property::parse(name) {
        Some(property) =>
          table[property] = decode_binding(property, binding, join(path, name))
        None => invalid(join(path, name), "unknown property")
      }
    }
    bindings[id] = table
  }
  let parents = check_tree(nodes, root)
  let scene = {
    size: (size[0], size[1]),
    duration,
    root,
    nodes,
    bindings,
    clocks,
    inputs,
    parents,
  }
  check_references(scene)
  scene
}

///|
fn check_tree(
  nodes : Map[String, Node],
  root : String,
) -> Map[String, String] raise DecodeError {
  match nodes.get(root) {
    Some(Group(_)) => ()
    Some(_) => invalid(join("nodes", root), "root must be a group")
    None => invalid("root", "unknown root \{root}")
  }
  let parents : Map[String, String] = Map([])
  for id, node in nodes {
    guard node is Group(children) else { continue }
    for child in children {
      if !nodes.contains(child) {
        invalid(join("nodes", id), "unknown child \{child}")
      }
      if child == root || parents.contains(child) {
        invalid(join("nodes", child), "has more than one parent")
      }
      parents[child] = id
    }
  }
  for id, _ in nodes {
    let mut at = id
    let mut steps = 0
    while at != root {
      guard parents.get(at) is Some(parent) else {
        invalid(join("nodes", id), "is not reachable from the root")
        break
      }
      at = parent
      steps += 1
      if steps > nodes.length() {
        invalid(join("nodes", id), "cycle in the node tree")
      }
    }
  }
  parents
}

///|
fn is_driver(scene : Scene, id : String) -> Bool {
  id == TIME ||
  scene.clocks.contains(id) ||
  scene.inputs.get(id) is Some(Range(_, _, _))
}

///|
fn check_binding(
  scene : Scene,
  binding : Binding,
  path : String,
) -> Unit raise DecodeError {
  match binding {
    Const(_) => ()
    Keys(clock, _) =>
      if !is_driver(scene, clock) {
        invalid(path, "unknown clock or range \{clock}")
      }
    Match(input, cases, default) => {
      guard scene.inputs.get(input) is Some(Choice(values, _, _, _)) else {
        invalid(path, "match input \{input} is not a choice")
        return
      }
      for value, each in cases {
        if !values.contains(value) {
          invalid(
            join(join(path, "cases"), value),
            "\{value} is not a value of \{input}",
          )
        }
        check_binding(scene, each, join(join(path, "cases"), value))
      }
      if default is Some(each) {
        check_binding(scene, each, join(path, "default"))
      }
    }
  }
}

///|
fn check_references(scene : Scene) -> Unit raise DecodeError {
  for id, _ in scene.nodes {
    if id == TIME {
      invalid(join("nodes", id), "\{TIME} is a reserved id")
    }
  }
  for id, clock in scene.clocks {
    let path = join("clocks", id)
    if id == TIME || scene.nodes.contains(id) || scene.inputs.contains(id) {
      invalid(path, "id is already declared")
    }
    if !is_driver(scene, clock.parent()) {
      invalid(path, "unknown clock or range \{clock.parent()}")
    }
    let mut at = clock.parent()
    for _ in 0..<scene.clocks.length() {
      match scene.clocks.get(at) {
        Some(next) => {
          if at == id {
            invalid(path, "clock parents form a cycle")
          }
          at = next.parent()
        }
        None => break
      }
    }
    if scene.clocks.contains(at) {
      invalid(path, "clock parents form a cycle")
    }
  }
  for id, table in scene.bindings {
    for property, binding in table {
      check_binding(scene, binding, join(join("bindings", id), property.name()))
    }
  }
}
