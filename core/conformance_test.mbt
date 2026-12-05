///|
/// Fixtures come from scripts/fixtures.ts: motionir's own frame values.
let fixture_names : Array[String] = [
  "launch", "checkout", "deploy", "nested-spans", "loop-in-span", "composed",
]

///|
let tolerance = 1.0e-6

///|
fn obj(json : Json) -> Map[String, Json] {
  guard json is Object(map) else { abort("expected object") }
  map
}

///|
fn nums(json : Json) -> Array[Double] {
  guard json is Array(items) else { abort("expected array") }
  items.map(item => {
    guard item is Number(n, ..) else { abort("expected number") }
    n
  })
}

///|
fn num(json : Json) -> Double {
  guard json is Number(n, ..) else { abort("expected number") }
  n
}

///|
struct Report {
  mut worst : Double
  mut checked : Int32
  failures : Array[String]
}

///|
fn Report::close(
  self : Report,
  what : String,
  got : Array[Double],
  want : Array[Double],
) -> Unit {
  for i, w in want {
    let err = (got[i] - w).abs()
    self.checked += 1
    if err > self.worst {
      self.worst = err
    }
    if err > tolerance && self.failures.length() < 20 {
      self.failures.push("\{what}[\{i}]: got \{got[i]}, want \{w}")
    }
  }
}

///|
fn Report::same(self : Report, what : String, ok : Bool) -> Unit {
  self.checked += 1
  if !ok && self.failures.length() < 20 {
    self.failures.push("\{what} differs")
  }
}

///|
fn matrix(m : @core.Matrix) -> Array[Double] {
  [m.a, m.b, m.c, m.d, m.e, m.f]
}

///|
fn color(c : (Double, Double, Double, Double)) -> Array[Double] {
  [c.0, c.1, c.2, c.3]
}

///|
fn check_fixture(name : String) -> Report raise {
  let text = @testkit.read_text("core/fixtures/\{name}.json")
  assert_true(text.length() > 0, msg="missing fixture \{name}")
  let top = obj(@json.parse(text))
  let scene = @core.decode_scene(top["scene"])
  let report = { worst: 0.0, checked: 0, failures: [], }
  guard top["samples"] is Array(samples) else { abort("samples") }
  for sample in samples {
    let sample = obj(sample)
    let t = num(sample["t"])
    let frame = @core.frame(scene, t)
    for id, want in obj(sample["nodes"]) {
      let want = obj(want)
      let got = frame.nodes[id]
      let at = "\{name} t=\{t} \{id}"
      report.close("\{at} local", matrix(got.matrix), nums(want["local"]))
      report.close("\{at} world", matrix(got.world), nums(want["world"]))
      report.close("\{at} localOpacity", [got.local_opacity], [
        num(want["localOpacity"]),
      ])
      report.close("\{at} opacity", [got.opacity], [num(want["opacity"])])
      report.close("\{at} size", [got.size.0, got.size.1], nums(want["size"]))
      report.close("\{at} fill", color(got.fill), nums(want["fill"]))
      report.close("\{at} radius", [got.radius], [num(want["radius"])])
      report.close("\{at} strokeWidth", [got.stroke_width], [
        num(want["strokeWidth"]),
      ])
      report.close(
        "\{at} strokeColor",
        color(got.stroke_color),
        nums(want["strokeColor"]),
      )
      report.same("\{at} visible", (want["visible"] is True) == got.visible)
      let content = match want["content"] {
        String(s) => Some(s)
        _ => None
      }
      report.same("\{at} content", content == got.content)
    }
  }
  report
}

///|
test "conformance with motionir fixtures" {
  let failures = []
  for name in fixture_names {
    let report = check_fixture(name)
    println("\{name}: \{report.checked} values, max error \{report.worst}")
    failures.append(report.failures)
  }
  if !failures.is_empty() {
    fail(failures.join("\n"))
  }
}

///|
test "decode errors name the offending path" {
  let bad =
    #|{"size":[10,10],"duration":1,"root":"root","nodes":{"root":{"kind":"group","children":["a"]},"a":{"kind":"rect"}},
    #| "bindings":{"a":{"offset":{"kind":"keys","clock":"nope","keys":[{"at":0,"value":[0,0],"ease":{"kind":"linear"}}]}}},
    #| "clocks":{},"inputs":{}}
  let message = try {
    ignore(@core.parse_scene(bad))
    "decoded"
  } catch {
    err => err.message()
  }
  assert_eq(message, "bindings.a.offset: unknown clock or range nope")
  let bad_value =
    #|{"size":[10,10],"duration":1,"root":"root","nodes":{"root":{"kind":"group","children":[]}},
    #| "bindings":{"root":{"fill":{"kind":"const","value":[1,0,0]}}},"clocks":{},"inputs":{}}
  let message = try {
    ignore(@core.parse_scene(bad_value))
    "decoded"
  } catch {
    err => err.message()
  }
  assert_eq(message, "bindings.root.fill.value: expected 4 finite numbers")
}

///|
test "cubic ease matches its curve endpoints and midpoint symmetry" {
  let curve = @core.Cubic(0.42, 0.0, 0.58, 1.0)
  assert_eq(@core.ease(curve, 0.0), 0.0)
  assert_eq(@core.ease(curve, 1.0), 1.0)
  assert_true((@core.ease(curve, 0.5) - 0.5).abs() < 1.0e-9)
  assert_eq(@core.ease(@core.Step, 0.99), 0.0)
}
