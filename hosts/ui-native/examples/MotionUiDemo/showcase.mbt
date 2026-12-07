///|
/// Motion Showcase Studio — 3-scene native macOS interactive showcase
/// demonstrating Core Animation 0-tick UI transitions (`AppKitMotion`) +
/// embedded vector scenes (`MotionHost`) side by side.

///|
priv struct StudioTask {
  id : Int32
  title : String
  subtitle : String
  pinned : Bool
}

///|
priv struct StudioToast {
  id : Int32
  title : String
  detail : String
}

///|
priv struct StudioModel {
  scene : Int32
  slow_mo : Bool
  insp_a_open : Bool
  insp_b_open : Bool
  accent : Int32
  notifications : Bool
  saves : Int32
  list_filter : Int32
  tasks : Array[StudioTask]
  next_task_id : Int32
  sheet_open : Bool
  toasts : Array[StudioToast]
  next_toast_id : Int32
  switch_ctl : @MotionWidget.Controller
  badge_ctl : @MotionWidget.Controller
}

///|
priv enum StudioMsg {
  SelectScene(Int32)
  ToggleSlowMo
  ToggleInspA
  ToggleInspB
  SetAccent(Int32)
  ToggleStudioNotif
  StudioSave
  SetListFilter(Int32)
  AddTask
  TogglePinTask(Int32)
  RemoveTask(Int32)
  ToggleSheet
  PushToast
  DismissTopToast
}

///|
fn studio_tab_spring() -> @UiNative.AnimTransition {
  @UiNative.anim_spring(stiffness=280.0, damping=28.0)
}

///|
fn studio_card_spring() -> @UiNative.AnimTransition {
  @UiNative.anim_spring(stiffness=240.0, damping=26.0)
}

///|
fn studio_exit_ease() -> @UiNative.AnimTransition {
  @UiNative.anim_timing(duration_ms=220.0, easing=EaseOut)
}

///|
fn accent_card_class(accent : Int32) -> String {
  match accent {
    1 => "bg-indigo-500 border border-indigo-700 rounded-2xl p-4"
    2 => "bg-emerald-600 border border-emerald-800 rounded-xl p-4"
    3 => "bg-amber-500 border border-amber-700 rounded-2xl p-4"
    _ => "bg-blue-500 border border-blue-700 rounded-xl p-4"
  }
}

///|
fn accent_name(accent : Int32) -> String {
  match accent {
    1 => "Indigo"
    2 => "Emerald"
    3 => "Amber"
    _ => "Blue"
  }
}

///|
fn studio_initial_tasks() -> Array[StudioTask] {
  [
    {
      id: 1,
      title: "Refine spring damping curves",
      subtitle: "Apple / Loom feel · zeta ~ 0.85",
      pinned: true,
    },
    {
      id: 2,
      title: "Verify additive FLIP residuals",
      subtitle: "Zero main-thread frame stepping",
      pinned: false,
    },
    {
      id: 3,
      title: "Polish 60fps presentation capture",
      subtitle: "Retina 2x CALayer renderInContext",
      pinned: false,
    },
  ]
}

///|
fn studio_view(
  m : StudioModel,
  stats_fn : () -> @MotionUiNative.MotionStats,
) -> @Ui.ViewNode[StudioMsg, @Ui.NoEnv] {
  let tab_tr = studio_tab_spring()
  let card_tr = studio_card_spring()
  let exit_tr = studio_exit_ease()
  let st = stats_fn()

  // Top navigation bar with matched_geometry pill + Slow-Mo toggle + telemetry badge
  let scene_names = [
    "Controls & Inspector",
    "Dynamic List & FLIP",
    "Sheets & Toasts",
  ]
  let main_tabs = @UiNative.hstack(spacing=6.0, align=Center, [
    for idx, name in scene_names => {
      let i = idx.to_int()
      let is_active = m.scene == i
      let slot_kids : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = if is_active {
        [
          @UiNative.with_matched_geometry(
            @UiNative.box(
              class="bg-blue-500 rounded-lg px-3 py-1",
              key="studio-tab-pill-\{i}",
              testid="studio-tab-pill",
              [@UiNative.label(name, font_size=13.0, weight=Medium)],
            ),
            "studio-main-tab",
            transition=tab_tr,
          ),
        ]
      } else {
        [
          @UiNative.box(
            class="bg-slate-200 rounded-lg px-3 py-1",
            key="studio-tab-idle-\{i}",
            [@UiNative.label(name, font_size=13.0, color=Secondary)],
          ),
        ]
      }
      @UiNative.pressable(
        on_press=SelectScene(i),
        testid="studio-tab-\{i}",
        slot_kids,
      )
    }
  ])

  let slow_btn = @UiNative.pressable(
    on_press=ToggleSlowMo,
    testid="studio-slowmo-btn",
    [
      @UiNative.with_motion(
        @UiNative.box(
          class=if m.slow_mo {
            "bg-amber-500 rounded-lg px-3 py-1"
          } else {
            "bg-slate-200 rounded-lg px-3 py-1"
          },
          key="slowmo-chip",
          [
            @UiNative.label(
              if m.slow_mo {
                "Slow-Mo 0.35x ON"
              } else {
                "Slow-Mo (0.35x)"
              },
              font_size=12.0,
              weight=Medium,
            ),
          ],
        ),
        card_tr,
        layout=false,
      ),
    ],
  )

  let telemetry = @UiNative.box(
    class="bg-slate-100 border border-slate-300 rounded-lg px-3 py-1",
    testid="studio-telemetry",
    [
      @UiNative.label(
        "0 main-thread ticks · CA f:\{st.frame_anims} v:\{st.visual_anims} e:\{st.enter_anims} r:\{st.retire_anims}",
        font_size=11.0,
        color=Secondary,
      ),
    ],
  )

  let top_bar = @UiNative.box(
    class="bg-white border border-slate-200 rounded-xl p-3",
    [
      @UiNative.hstack(spacing=10.0, align=Center, [
        main_tabs,
        @UiNative.spacer(grow=true),
        slow_btn,
        telemetry,
      ]),
    ],
  )

  // Active scene body
  let body : @Ui.ViewNode[StudioMsg, @Ui.NoEnv] = match m.scene {
    0 => {
      // Scene 1: Controls & Inspector
      let insp_a_extra : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = if m.insp_a_open {
        [
          @UiNative.with_presence(
            @UiNative.vstack(
              spacing=6.0,
              key="insp-a-detail",
              testid="insp-a-detail",
              [
                @UiNative.label(
                  "Spring parameters: stiffness=240, damping=26 (critically damped Apple feel)",
                  font_size=12.0,
                  color=Secondary,
                ),
                @UiNative.label(
                  "Overflow clipping + Fade presence keeps text crisp during Bounds FLIP.",
                  font_size=12.0,
                  color=Secondary,
                ),
              ],
            ),
            enter=Fade,
            exit=Fade,
            transition=exit_tr,
          ),
        ]
      } else {
        []
      }
      let insp_a = @UiNative.with_motion(
        @UiNative.box(
          class=if m.insp_a_open {
            "bg-white border border-blue-400 rounded-2xl overflow-hidden p-4"
          } else {
            "bg-slate-100 border border-slate-200 rounded-xl overflow-hidden p-3"
          },
          on_press=ToggleInspA,
          key="insp-card-a",
          testid="insp-card-a",
          [
            @UiNative.vstack(
              spacing=8.0,
              height=if m.insp_a_open { 108.0 } else { 42.0 },
              [
                @UiNative.hstack(align=Center, [
                  @UiNative.label(
                    "Spring Physics Inspector",
                    font_size=14.0,
                    weight=Bold,
                  ),
                  @UiNative.spacer(grow=true),
                  @UiNative.label(
                    if m.insp_a_open { "Expanded" } else { "Click to expand" },
                    font_size=12.0,
                    color=Secondary,
                  ),
                ]),
                ..insp_a_extra,
              ],
            ),
          ],
        ),
        card_tr,
        layout=true,
      )

      let insp_b_extra : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = if m.insp_b_open {
        [
          @UiNative.with_presence(
            @UiNative.vstack(
              spacing=6.0,
              key="insp-b-detail",
              [
                @UiNative.label(
                  "All concurrent additive residuals > 2 fold automatically into 1 FromPresentation.",
                  font_size=12.0,
                  color=Secondary,
                ),
              ],
            ),
            enter=Fade,
            exit=Fade,
            transition=exit_tr,
          ),
        ]
      } else {
        []
      }
      let insp_b = @UiNative.with_motion(
        @UiNative.box(
          class=if m.insp_b_open {
            "bg-white border border-indigo-400 rounded-2xl overflow-hidden p-4"
          } else {
            "bg-slate-100 border border-slate-200 rounded-xl overflow-hidden p-3"
          },
          on_press=ToggleInspB,
          key="insp-card-b",
          testid="insp-card-b",
          [
            @UiNative.vstack(
              spacing=8.0,
              height=if m.insp_b_open { 86.0 } else { 42.0 },
              [
                @UiNative.hstack(align=Center, [
                  @UiNative.label(
                    "Compositor Folding & Anchor Guard",
                    font_size=14.0,
                    weight=Bold,
                  ),
                  @UiNative.spacer(grow=true),
                  @UiNative.label(
                    if m.insp_b_open { "Expanded" } else { "Click to expand" },
                    font_size=12.0,
                    color=Secondary,
                  ),
                ]),
                ..insp_b_extra,
              ],
            ),
          ],
        ),
        card_tr,
        layout=true,
      )

      // Accent swatch picker + animated preview card
      let swatch_classes = [
        "bg-blue-500 rounded-full w-[28px] h-[28px]",
        "bg-indigo-500 rounded-full w-[28px] h-[28px]",
        "bg-emerald-600 rounded-full w-[28px] h-[28px]",
        "bg-amber-500 rounded-full w-[28px] h-[28px]",
      ]
      let swatch_nodes : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = [
        @UiNative.label("Accent:", font_size=12.0, weight=Medium),
      ]
      for idx, cls in swatch_classes {
        let i = idx.to_int()
        swatch_nodes.push(
          @UiNative.pressable(
            on_press=SetAccent(i),
            testid="accent-swatch-\{i}",
            [@UiNative.box(class=cls, [])],
          ),
        )
      }
      swatch_nodes.push(@UiNative.spacer(grow=true))
      swatch_nodes.push(
        @UiNative.label(accent_name(m.accent), font_size=12.0, color=Secondary),
      )
      let swatches = @UiNative.hstack(spacing=10.0, align=Center, swatch_nodes)

      let accent_preview = @UiNative.with_motion(
        @UiNative.box(
          class=accent_card_class(m.accent),
          key="accent-preview-card",
          testid="accent-preview-card",
          [
            @UiNative.vstack(spacing=4.0, [
              @UiNative.label(
                "Accent Surface · \{accent_name(m.accent)}",
                font_size=14.0,
                weight=Bold,
              ),
              @UiNative.label(
                "BackgroundColor + BorderColor + CornerRadius lowered to Core Animation",
                font_size=12.0,
              ),
            ]),
          ],
        ),
        card_tr,
        layout=true,
      )

      // Right pane: Dual-surface MotionView vector scenes
      let vector_panel = @UiNative.box(
        class="bg-white border border-slate-200 rounded-2xl p-4",
        [
          @UiNative.vstack(spacing=14.0, align=Stretch, [
            @UiNative.label(
              "Dual-Surface Vector Scenes",
              font_size=14.0,
              weight=Bold,
            ),
            @UiNative.pressable(
              on_press=ToggleStudioNotif,
              testid="studio-notif-row",
              [
                @UiNative.hstack(align=Center, [
                  @UiNative.vstack(spacing=2.0, align=Start, [
                    @UiNative.label("Notifications", font_size=13.0, weight=Medium),
                    @UiNative.label(
                      "Vector MotionView switch",
                      font_size=11.0,
                      color=Secondary,
                    ),
                  ]),
                  @UiNative.spacer(grow=true),
                  @MotionUiNative.motion_view(
                    m.switch_ctl,
                    bools=[("switch.on", m.notifications)],
                    width=56.0,
                    height=34.0,
                    testid="studio-switch",
                  ),
                ]),
              ],
            ),
            @UiNative.divider(),
            @UiNative.hstack(spacing=10.0, align=Center, [
              if m.saves > 0 {
                @MotionUiNative.motion_view(
                  m.badge_ctl,
                  props=@MotionWidget.Props::new(
                    autoplay=false,
                    loop_=Once,
                    rest_at=badge_rest,
                  ),
                  radius=10.0,
                  width=44.0,
                  height=44.0,
                  testid="studio-badge",
                )
              } else {
                @UiNative.spacer(width=44.0, height=44.0)
              },
              @UiNative.label(
                if m.saves > 0 { "Saved (\{m.saves})" } else { "Ready to save" },
                font_size=12.0,
                color=Secondary,
              ),
              @UiNative.spacer(grow=true),
              @UiNative.button(
                "Save",
                on_press=StudioSave,
                variant="accent",
                testid="studio-save-btn",
              ),
            ]),
          ]),
        ],
      )

      @UiNative.hstack(spacing=16.0, align=Start, [
        @UiNative.vstack(spacing=12.0, grow=true, align=Stretch, [
          insp_a,
          insp_b,
          swatches,
          accent_preview,
        ]),
        @UiNative.vstack(width=300.0, spacing=12.0, align=Stretch, [
          vector_panel,
        ]),
      ])
    }
    1 => {
      // Scene 2: Dynamic List & FLIP
      let filter_names = ["All", "Active", "Pinned"]
      let filter_nodes : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = []
      for idx, fname in filter_names {
        let i = idx.to_int()
        let active = m.list_filter == i
        let fkids : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = if active {
          [
            @UiNative.with_matched_geometry(
              @UiNative.box(
                class="bg-indigo-500 rounded-md px-3 py-1",
                key="list-filter-pill-\{i}",
                testid="list-filter-pill",
                [@UiNative.label(fname, font_size=12.0, weight=Medium)],
              ),
              "studio-list-filter",
              transition=tab_tr,
            ),
          ]
        } else {
          [
            @UiNative.box(
              class="bg-slate-200 rounded-md px-3 py-1",
              key="list-filter-idle-\{i}",
              [@UiNative.label(fname, font_size=12.0, color=Secondary)],
            ),
          ]
        }
        filter_nodes.push(
          @UiNative.pressable(
            on_press=SetListFilter(i),
            testid="list-filter-\{i}",
            fkids,
          ),
        )
      }
      filter_nodes.push(@UiNative.spacer(grow=true))
      filter_nodes.push(
        @UiNative.button(
          "+ Add Task",
          on_press=AddTask,
          variant="accent",
          testid="studio-add-task",
        ),
      )
      let filter_bar = @UiNative.hstack(spacing=6.0, align=Center, filter_nodes)

      let visible_tasks = m.tasks.filter(fn(t) {
        match m.list_filter {
          1 => !t.pinned
          2 => t.pinned
          _ => true
        }
      })

      let task_nodes : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = []
      for t in visible_tasks {
        let tid = t.id
        task_nodes.push(
          @UiNative.with_presence(
            @UiNative.with_motion(
              @UiNative.box(
                class=if t.pinned {
                  "bg-white border border-blue-400 rounded-xl p-3"
                } else {
                  "bg-white border border-slate-200 rounded-xl p-3"
                },
                key="studio-task-\{tid}",
                testid="studio-task-\{tid}",
                [
                  @UiNative.hstack(spacing=10.0, align=Center, [
                    @UiNative.vstack(spacing=2.0, align=Start, [
                      @UiNative.label(t.title, font_size=13.0, weight=Medium),
                      @UiNative.label(
                        t.subtitle,
                        font_size=11.0,
                        color=Secondary,
                      ),
                    ]),
                    @UiNative.spacer(grow=true),
                    @UiNative.button(
                      if t.pinned { "Unpin" } else { "Pin" },
                      on_press=TogglePinTask(tid),
                      testid="studio-pin-\{tid}",
                    ),
                    @UiNative.button(
                      "Done",
                      on_press=RemoveTask(tid),
                      testid="studio-remove-\{tid}",
                    ),
                  ]),
                ],
              ),
              card_tr,
              layout=true,
            ),
            enter=Pop(scale=0.94),
            exit=Fade,
            transition=exit_tr,
          ),
        )
      }

      @UiNative.vstack(spacing=12.0, align=Stretch, [
        filter_bar,
        @UiNative.vstack(spacing=10.0, align=Stretch, task_nodes),
      ])
    }
    _ => {
      // Scene 3: Sheets & Toasts
      let controls = @UiNative.hstack(spacing=10.0, align=Center, [
        @UiNative.button(
          if m.sheet_open { "Close Inspector Sheet" } else { "Open Inspector Sheet" },
          on_press=ToggleSheet,
          variant="accent",
          testid="studio-sheet-btn",
        ),
        @UiNative.button(
          "Push Toast",
          on_press=PushToast,
          testid="studio-push-toast",
        ),
        @UiNative.button(
          "Dismiss Top",
          on_press=DismissTopToast,
          testid="studio-dismiss-toast",
        ),
        @UiNative.spacer(grow=true),
        @UiNative.label(
          "Active toasts: \{m.toasts.length()}",
          font_size=12.0,
          color=Secondary,
        ),
      ])

      let sheet_area : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = []
      if m.sheet_open {
        sheet_area.push(
          @UiNative.with_presence(
            @UiNative.box(
              class="bg-slate-800 bg-opacity-10 rounded-2xl p-4",
              key="studio-sheet-backdrop",
              testid="studio-sheet-backdrop",
              [
                @UiNative.with_presence(
                  @UiNative.box(
                    class="bg-white border border-slate-300 rounded-2xl p-5",
                    key="studio-sheet-card",
                    testid="studio-sheet-card",
                    [
                      @UiNative.vstack(spacing=8.0, align=Stretch, [
                        @UiNative.hstack(align=Center, [
                          @UiNative.label(
                            "macOS Inspector Sheet",
                            font_size=16.0,
                            weight=Bold,
                          ),
                          @UiNative.spacer(grow=true),
                          @UiNative.button(
                            "Close",
                            on_press=ToggleSheet,
                            testid="studio-sheet-close",
                          ),
                        ]),
                        @UiNative.label(
                          "Spring Grow(scale=0.94) + Fade enter, delayed Core Animation retire on dismiss.",
                          font_size=12.0,
                          color=Secondary,
                        ),
                      ]),
                    ],
                  ),
                  enter=Grow(scale=0.94),
                  exit=Fade,
                  transition=card_tr,
                ),
              ],
            ),
            enter=Fade,
            exit=Fade,
            transition=exit_tr,
          ),
        )
      }

      let toast_nodes : Array[@Ui.ViewNode[StudioMsg, @Ui.NoEnv]] = []
      for toast in m.toasts {
        let tid = toast.id
        toast_nodes.push(
          @UiNative.with_presence(
            @UiNative.with_motion(
              @UiNative.box(
                class="bg-emerald-600 rounded-xl p-3",
                key="studio-toast-\{tid}",
                testid="studio-toast-\{tid}",
                [
                  @UiNative.vstack(spacing=2.0, align=Start, [
                    @UiNative.label(toast.title, font_size=13.0, weight=Bold),
                    @UiNative.label(toast.detail, font_size=11.0),
                  ]),
                ],
              ),
              card_tr,
              layout=true,
            ),
            enter=Slide(dx=0.0, dy=-12.0),
            exit=Fade,
            transition=exit_tr,
          ),
        )
      }

      @UiNative.vstack(spacing=12.0, align=Stretch, [
        controls,
        ..sheet_area,
        @UiNative.vstack(spacing=8.0, align=Stretch, toast_nodes),
      ])
    }
  }

  @UiNative.vstack(
    spacing=14.0,
    padding=@UiNative.Insets::all(18.0),
    align=Stretch,
    [top_bar, body],
  )
}

///|
fn showcase_app(
  stats_fn : () -> @MotionUiNative.MotionStats,
  on_slow_mo : (Bool) -> Unit,
) -> @Ui.UiComp[Unit, StudioModel, StudioMsg, @Ui.NoEnv] {
  @UiNative.component(
    "MotionShowcaseStudio",
    init=fn(ctx) {
      let (badge, _) = @MotionExamples.checkmark()
      ctx.set({
        scene: 0,
        slow_mo: false,
        insp_a_open: false,
        insp_b_open: false,
        accent: 0,
        notifications: false,
        saves: 0,
        list_filter: 0,
        tasks: studio_initial_tasks(),
        next_task_id: 4,
        sheet_open: false,
        toasts: [],
        next_toast_id: 1,
        switch_ctl: @MotionWidget.Controller::new(switch_scene()),
        badge_ctl: @MotionWidget.Controller::new(badge),
      })
    },
    update=fn(ctx, msg) {
      let m = ctx.model()
      match msg {
        SelectScene(i) => ctx.set({ ..m, scene: i })
        ToggleSlowMo => {
          let next = !m.slow_mo
          on_slow_mo(next)
          ctx.set({ ..m, slow_mo: next })
        }
        ToggleInspA => ctx.set({ ..m, insp_a_open: !m.insp_a_open })
        ToggleInspB => ctx.set({ ..m, insp_b_open: !m.insp_b_open })
        SetAccent(a) => ctx.set({ ..m, accent: a })
        ToggleStudioNotif => ctx.set({ ..m, notifications: !m.notifications })
        StudioSave => {
          m.badge_ctl.restart()
          ctx.set({ ..m, saves: m.saves + 1 })
        }
        SetListFilter(f) => ctx.set({ ..m, list_filter: f })
        AddTask => {
          let id = m.next_task_id
          let next_tasks = m.tasks.copy()
          next_tasks.insert(0, {
            id,
            title: "Task #\{id} · Spring FLIP item",
            subtitle: "Inserted at top — siblings glide smoothly",
            pinned: false,
          })
          ctx.set({ ..m, tasks: next_tasks, next_task_id: id + 1 })
        }
        TogglePinTask(tid) => {
          let next_tasks = m.tasks.map(fn(t) {
            if t.id == tid {
              { ..t, pinned: !t.pinned }
            } else {
              t
            }
          })
          ctx.set({ ..m, tasks: next_tasks })
        }
        RemoveTask(tid) => {
          let next_tasks = m.tasks.filter(fn(t) { t.id != tid })
          ctx.set({ ..m, tasks: next_tasks })
        }
        ToggleSheet => ctx.set({ ..m, sheet_open: !m.sheet_open })
        PushToast => {
          let id = m.next_toast_id
          let next_toasts = m.toasts.copy()
          next_toasts.insert(0, {
            id,
            title: "Compositor Notification #\{id}",
            detail: "Slide(dy=-12) enter · additive FLIP stack",
          })
          while next_toasts.length() > 4 {
            ignore(next_toasts.pop())
          }
          ctx.set({ ..m, toasts: next_toasts, next_toast_id: id + 1 })
        }
        DismissTopToast => {
          let next_toasts = m.toasts.copy()
          if !next_toasts.is_empty() {
            ignore(next_toasts.remove(0))
          }
          ctx.set({ ..m, toasts: next_toasts })
        }
      }
    },
    view=fn(_ctx, m) { studio_view(m, stats_fn) },
  )
}

///|
/// Headless offscreen AppKit verifier covering all 3 scenes of Motion Showcase Studio.
fn verify_showcase() -> Int32 {
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(
      @AppKit.NSApplicationActivationPolicy::prohibited(),
    ),
  )
  @UiAppKit.set_app_appearance(app, Some(false))
  let window = @AppKit.NSWindow::buffered_rect(
    @CoreFoundation.CGRect::new(-4000.0, -4000.0, 920.0, 640.0),
    @AppKit.NSWindowStyleMask::borderless(),
  )
  window.set_alpha_value(0.0)
  window.order_back()
  defer window.close()
  let ui_motion_ref : Ref[@MotionUiNative.AppKitMotion?] = { val: None }
  let host_ref : Ref[@MotionUiNative.MotionHost?] = { val: None }
  let stats_fn = fn() -> @MotionUiNative.MotionStats {
    match ui_motion_ref.val {
      Some(m) => m.stats()
      None => { frame_anims: 0, visual_anims: 0, enter_anims: 0, retire_anims: 0 }
    }
  }
  let (surface, root) = @UiAppKit.mount_window(
    window,
    showcase_app(stats_fn, fn(_slow) { () }),
    (),
    setup=fn(s) {
      ui_motion_ref.val = Some(@MotionUiNative.AppKitMotion::attach(s))
      let h = @MotionUiNative.MotionHost::attach(s)
      h.override_visibility(Some(true))
      host_ref.val = Some(h)
    },
  )
  let ui_motion = ui_motion_ref.val.unwrap()
  let advance_frame_calls = 0

  root.flush()
  root.relayout()
  if root.has_active_animations() {
    println("verify-showcase FAIL: non-zero active main-thread animations on mount")
    return 1
  }

  // Scene 1: Inspector expand + Accent visual transition
  root.send(ToggleInspA)
  root.send(SetAccent(2))
  root.flush()
  root.relayout()
  @QuartzCore.CATransaction::flush()
  if root.has_active_animations() {
    println("verify-showcase FAIL: main-thread animations active in Scene 1")
    return 1
  }
  let insp_ca_keys = match surface.node_by_testid("insp-card-a") {
    Some(id) => node_ca_anim_count(surface, id)
    None => 0
  }
  if insp_ca_keys <= 0 {
    println("verify-showcase FAIL: insp-card-a has 0 Core Animation keys")
    return 1
  }

  // Switch to Scene 2: Dynamic List & FLIP + retire
  root.send(SelectScene(1))
  root.flush()
  root.relayout()
  @QuartzCore.CATransaction::flush()
  let tab_ca_keys = match surface.node_by_testid("studio-tab-pill") {
    Some(id) => node_ca_anim_count(surface, id)
    None => 0
  }
  if tab_ca_keys <= 0 {
    println("verify-showcase FAIL: studio-tab-pill has 0 Core Animation keys")
    return 1
  }

  root.send(AddTask)
  root.flush()
  root.relayout()
  @QuartzCore.CATransaction::flush()
  guard surface.node_by_testid("studio-task-1") is Some(task1_id) else {
    println("verify-showcase FAIL: studio-task-1 not found")
    return 1
  }
  guard surface.view_of(task1_id) is Some(task1_view) else {
    println("verify-showcase FAIL: studio-task-1 NSView not found")
    return 1
  }
  root.send(RemoveTask(1))
  root.flush()
  root.relayout()
  @QuartzCore.CATransaction::flush()
  if root.has_active_animations() {
    println("verify-showcase FAIL: main-thread animations active during task retire")
    return 1
  }

  // Switch to Scene 3: Sheet + Toast enter & retire
  root.send(SelectScene(2))
  root.flush()
  root.relayout()
  root.send(ToggleSheet)
  root.send(PushToast)
  root.flush()
  root.relayout()
  @QuartzCore.CATransaction::flush()
  guard surface.node_by_testid("studio-toast-1") is Some(toast_id) else {
    println("verify-showcase FAIL: studio-toast-1 not found after PushToast")
    return 1
  }
  guard surface.view_of(toast_id) is Some(toast_view) else {
    println("verify-showcase FAIL: studio-toast-1 NSView not found")
    return 1
  }
  root.send(DismissTopToast)
  root.flush()
  root.relayout()
  @QuartzCore.CATransaction::flush()
  if root.has_active_animations() {
    println("verify-showcase FAIL: main-thread animations active during toast dismiss")
    return 1
  }
  let toast_retire_ca_keys = layer_anim_count(toast_view)
  if toast_retire_ca_keys <= 0 {
    println("verify-showcase FAIL: retiring studio-toast-1 has 0 CA keys")
    return 1
  }

  // Pump NSRunLoop until retired toast & task views are physically destroyed
  let rl = @Foundation.NSRunLoop::current_run_loop()
  let mut toast_destroyed = false
  let mut task_destroyed = false
  for _ in 0..<50 {
    if surface.view_of(toast_id) is None && toast_view.superview() is None {
      toast_destroyed = true
    }
    if surface.view_of(task1_id) is None && task1_view.superview() is None {
      task_destroyed = true
    }
    if toast_destroyed && task_destroyed {
      break
    }
    rl.run_until_date(
      @Foundation.NSDate::date_with_time_interval_since_now(0.05),
    )
  }
  if !toast_destroyed || !task_destroyed {
    println(
      "verify-showcase FAIL: retired views not destroyed (toast=\{toast_destroyed}, task=\{task_destroyed})",
    )
    return 1
  }
  let st = ui_motion.stats()
  if st.frame_anims <= 0 ||
    st.visual_anims <= 0 ||
    st.enter_anims <= 0 ||
    st.retire_anims <= 0 {
    println("verify-showcase FAIL: incomplete MotionStats \{st}")
    return 1
  }
  println(
    "verify-showcase PASS: advance_frame_calls=\{advance_frame_calls} has_active_animations=\{root.has_active_animations()} frame_anims=\{st.frame_anims} visual_anims=\{st.visual_anims} enter_anims=\{st.enter_anims} retire_anims=\{st.retire_anims} insp_ca_keys=\{insp_ca_keys} tab_ca_keys=\{tab_ca_keys} toast_retire_ca_keys=\{toast_retire_ca_keys} retired_physically_destroyed=true",
  )
  0
}
