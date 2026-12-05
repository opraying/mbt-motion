///|
/// The toggle example's switch on a transparent, tight canvas: the same
/// component, minus the card behind it. Its caption sits below the canvas
/// and is clipped.
fn switch_scene() -> @motion.Scene {
  let s = @motion.scene(
    width=112,
    height=68,
    background=@motion.Color::rgba(0.0, 0.0, 0.0, a=0.0),
  )
  ignore(@examples.switch_(s, at=(56.0, 34.0)))
  s.build()
}

///|
priv struct Model {
  notifications : Bool
  saves : Int32
  progress : Double
  switch_ctl : @widget.Controller
  badge_ctl : @widget.Controller
}

///|
priv enum Msg {
  ToggleNotifications
  Save
}

///|
/// Time at which the checkmark badge has drawn its tick; shown instead of the
/// whole animation when Reduce Motion is on.
let badge_rest : Double = 1.2

///|
fn row_title(title : String, subtitle : String) -> @Ui.ViewNode[Msg, @Ui.NoEnv] {
  @UiNative.vstack(spacing=2.0, align=Start, [
    @UiNative.label(title, font_size=14.0, weight=Medium),
    @UiNative.label(subtitle, font_size=12.0, color=Secondary),
  ])
}

///|
fn settings_view(m : Model) -> @Ui.ViewNode[Msg, @Ui.NoEnv] {
  let switch_row = @UiNative.pressable(
    on_press=ToggleNotifications,
    grow=true,
    testid="notifications-row",
    [
      @UiNative.hstack(
        grow=true,
        align=Center,
        padding=@UiNative.Insets::xy(0.0, 6.0),
        [
          row_title("Notifications", "Banners and sounds"),
          @UiNative.spacer(grow=true),
          @motionview.motion_view(
            m.switch_ctl,
            bools=[("switch.on", m.notifications)],
            width=56.0,
            height=34.0,
            testid="notifications-switch",
          ),
        ],
      ),
    ],
  )
  let progress_row = @UiNative.vstack(spacing=8.0, [
    @UiNative.hstack(align=Center, [
      row_title("Backup", "Syncing to iCloud"),
      @UiNative.spacer(grow=true),
      @UiNative.label(
        "\{(m.progress * 100.0).round().to_int()}%",
        font_size=13.0,
        color=Secondary,
        testid="progress-text",
      ),
    ]),
    @UiNative.progress(value=m.progress, testid="backup-progress"),
  ])
  let save_row = @UiNative.hstack(spacing=12.0, align=Center, [
    if m.saves > 0 {
      @motionview.motion_view(
        m.badge_ctl,
        props=@widget.Props::new(autoplay=false, loop_=Once, rest_at=badge_rest),
        radius=10.0,
        width=44.0,
        height=44.0,
        testid="save-badge",
      )
    } else {
      @UiNative.spacer(width=44.0, height=44.0)
    },
    @UiNative.label(
      if m.saves > 0 {
        "Saved"
      } else {
        "Unsaved changes"
      },
      font_size=13.0,
      color=Secondary,
      testid="save-status",
    ),
    @UiNative.spacer(grow=true),
    @UiNative.button(
      "Save",
      on_press=Save,
      variant="accent",
      testid="save-button",
    ),
  ])
  @UiNative.vstack(
    spacing=14.0,
    padding=@UiNative.Insets::all(20.0),
    align=Stretch,
    [
      @UiNative.label("Settings", font_size=22.0, weight=Bold),
      switch_row,
      @UiNative.divider(),
      progress_row,
      @UiNative.divider(),
      save_row,
    ],
  )
}

///|
pub fn model_notes(c : @widget.Controller) -> Unit {
  c.on_state_change((layer, from, to) => {
    println("state \{c.id}: \{layer} \{from} -> \{to}")
  })
  c.on_complete(() => println("complete \{c.id}"))
}

///|
fn settings_app() -> @Ui.UiComp[Unit, Model, Msg, @Ui.NoEnv] {
  @UiNative.component(
    "SettingsDemo",
    init=fn(ctx) {
      let (badge, _) = @examples.checkmark()
      let m : Model = {
        notifications: false,
        saves: 0,
        progress: 0.35,
        switch_ctl: @widget.Controller::new(switch_scene()),
        badge_ctl: @widget.Controller::new(badge),
      }
      model_notes(m.switch_ctl)
      model_notes(m.badge_ctl)
      ctx.set(m)
    },
    update=fn(ctx, msg) {
      let m = ctx.model()
      match msg {
        ToggleNotifications =>
          ctx.set({ ..m, notifications: !m.notifications, })
        Save => {
          m.badge_ctl.restart()
          ctx.set({ ..m, saves: m.saves + 1, progress: 1.0, })
        }
      }
    },
    view=fn(_ctx, m) { settings_view(m) },
  )
}
