///|
/// Name under which the widget is registered with `define_view`.
pub let view_name : String = "motion"

///|
/// Controllers by id: a view names its controller in a prop, because ui-native
/// props carry only strings, numbers and flags.
let registry : Map[String, @MotionWidget.Controller] = Map([])

///|
/// A ui-native view that plays `ctl`'s scene. Needs a `MotionHost` attached to
/// the surface the app is mounted on.
///
/// - `props`: fit, alignment, autoplay, loop override, paused, rate,
///   essential, rest pose (see `@MotionWidget.Props`).
/// - `bools`, `numbers`, `choices`: inputs bound to app state; the input is
///   set when the value differs from the input's current one.
/// - `fires`: `(trigger, counter)`; the trigger fires when the counter grows.
/// - `restart`: a counter; the autoplay timeline restarts when it grows.
/// - `radius`: corner radius the picture is clipped to.
///
/// Without `width`/`height` the view is as big as the scene.
pub fn[Msg, R] motion_view(
  ctl : @MotionWidget.Controller,
  props~ : @MotionWidget.Props = @MotionWidget.Props::new(),
  bools~ : ArrayView[(String, Bool)] = [],
  numbers~ : ArrayView[(String, Double)] = [],
  choices~ : ArrayView[(String, String)] = [],
  fires~ : ArrayView[(String, Int32)] = [],
  restart? : Int32,
  radius~ : Double = 0.0,
  width? : Double,
  height? : Double,
  grow? : Bool,
  key? : String,
  testid? : String,
) -> @Ui.ViewNode[Msg, R] {
  registry[ctl.id] = ctl
  let list : Array[(String, @Ui.PropValue)] = [
    ("controller", Str(ctl.id)),
    ("fit", Str(props.fit.name())),
    ("align", Str(props.alignment.name())),
    ("loop", Str(props.loop_.name())),
    ("autoplay", Bool(props.autoplay)),
    ("paused", Bool(props.paused)),
    ("essential", Bool(props.essential)),
    ("rate", Num(props.rate)),
    ("rest_at", Num(props.rest_at.unwrap_or(-1.0))),
    ("radius", Num(radius)),
  ]
  for b in bools {
    list.push(("bool:\{b.0}", Bool(b.1)))
  }
  for n in numbers {
    list.push(("number:\{n.0}", Num(n.1)))
  }
  for c in choices {
    list.push(("choice:\{c.0}", Str(c.1)))
  }
  for f in fires {
    list.push(("fire:\{f.0}", Num(f.1.to_double())))
  }
  if restart is Some(n) {
    list.push(("restart", Num(n.to_double())))
  }
  @UiNative.custom_view(
    view_name,
    props=list,
    width?,
    height?,
    grow?,
    key?,
    testid?,
  )
}
