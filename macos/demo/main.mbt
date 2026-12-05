///|
fn names() -> String {
  @examples.all().map(e => e.name).join(", ")
}

///|
fn main {
  let args = @env.args()
  let given = args[1:].filter(a => !a.has_prefix("--"))
  if args.contains("--list") {
    for e in @examples.all() {
      println("\{e.name}: \{e.about}")
    }
    return
  }
  if args.contains("--verify") {
    let chosen = if given.is_empty() {
      @examples.all()
    } else {
      given.filter_map(@examples.find)
    }
    if chosen.length() != given.length() && !given.is_empty() {
      println("unknown example; have \{names()}")
      @env.exit(1)
      return
    }
    @env.exit(verify(chosen))
    return
  }
  let mut name = "toggle"
  let mut seconds = 0.0
  let mut frozen : Double? = None
  let mut out : String? = None
  let mut i = 1
  while i < args.length() {
    let arg = args[i]
    if arg == "--seconds" && i + 1 < args.length() {
      seconds = @string.parse_double(args[i + 1]) catch { _ => 0.0 }
      i += 2
      continue
    }
    if arg == "--snapshot" && i + 1 < args.length() {
      out = Some(args[i + 1])
      i += 2
      continue
    }
    if arg == "--at" && i + 1 < args.length() {
      frozen = Some(@string.parse_double(args[i + 1]) catch { _ => 0.0 })
      i += 2
      continue
    }
    if !arg.has_prefix("--") {
      name = arg
    }
    i += 1
  }
  guard @examples.find(name) is Some(example) else {
    println("mbt-motion: unknown example \{name}; have \{names()}")
    @env.exit(1)
    return
  }
  if out is Some(path) {
    @env.exit(
      snapshot(
        example,
        frozen.unwrap_or(0.0),
        path,
        2.0,
        native=args.contains("--native"),
      ),
    )
    return
  }
  run(example, scripted=args.contains("--script"), seconds~, frozen~)
}
