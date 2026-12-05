///|
fn main {
  let args = @env.args()
  if args.contains("--verify") {
    let given = args[1:].filter(a => !a.has_prefix("--"))
    let paths = if given.is_empty() {
      fixture_names.map(name => "core/fixtures/\{name}.json")
    } else {
      given
    }
    let code = verify(paths)
    @env.exit(code)
    return
  }
  let mut path = default_scene
  let mut seconds = 0.0
  let mut i = 1
  while i < args.length() {
    let arg = args[i]
    if arg == "--seconds" && i + 1 < args.length() {
      seconds = @string.parse_double(args[i + 1]) catch { _ => 0.0 }
      i += 2
      continue
    }
    if !arg.has_prefix("--") {
      path = arg
    }
    i += 1
  }
  let scene = load_scene(path) catch {
    err => {
      println("mbt-motion: \{err}")
      @env.exit(1)
      return
    }
  }
  run(scene, path, seconds)
}
