///|
/// Web Motion Showcase Studio — 3-scene interactive browser showcase
/// demonstrating Web Animations API (`DomMotion`) 0-tick UI transitions:
/// Controls & Inspector, Dynamic List & FLIP, and Sheets & Toasts.

///|
priv struct WebTask {
  id : Int32
  title : String
  subtitle : String
  pinned : Bool
}

///|
priv struct WebToast {
  id : Int32
  title : String
  detail : String
}

///|
struct WebStudioModel {
  scene : Int32
  slow_mo : Bool
  insp_a_open : Bool
  insp_b_open : Bool
  accent : Int32
  list_filter : Int32
  tasks : Array[WebTask]
  next_task_id : Int32
  sheet_open : Bool
  toasts : Array[WebToast]
  next_toast_id : Int32
}

///|
enum WebStudioMsg {
  SelectScene(Int32)
  ToggleSlowMo
  ToggleInspA
  ToggleInspB
  SetAccent(Int32)
  SetListFilter(Int32)
  AddTask
  TogglePinTask(Int32)
  RemoveTask(Int32)
  ToggleSheet
  PushToast
  DismissTopToast
}

///|
fn web_tab_spring() -> @UiNative.AnimTransition {
  @UiNative.anim_spring(stiffness=280.0, damping=28.0)
}

///|
fn web_card_spring() -> @UiNative.AnimTransition {
  @UiNative.anim_spring(stiffness=240.0, damping=26.0)
}

///|
fn web_exit_ease() -> @UiNative.AnimTransition {
  @UiNative.anim_timing(duration_ms=220.0, easing=EaseOut)
}

///|
fn web_accent_card_class(accent : Int32) -> String {
  match accent {
    1 => "bg-indigo-500 border border-indigo-700 rounded-2xl p-4"
    2 => "bg-emerald-600 border border-emerald-800 rounded-xl p-4"
    3 => "bg-amber-500 border border-amber-700 rounded-2xl p-4"
    _ => "bg-blue-500 border border-blue-700 rounded-xl p-4"
  }
}

///|
fn web_accent_name(accent : Int32) -> String {
  match accent {
    1 => "Indigo"
    2 => "Emerald"
    3 => "Amber"
    _ => "Blue"
  }
}

///|
fn web_initial_tasks() -> Array[WebTask] {
  [
    {
      id: 1,
      title: "Refine WAAPI spring keyframes",
      subtitle: "Closed-form Hermite fit · composite=add",
      pinned: true,
    },
    {
      id: 2,
      title: "Verify additive FLIP residuals",
      subtitle: "Zero main-thread rAF stepping",
      pinned: false,
    },
    {
      id: 3,
      title: "Audit retire_node flow locking",
      subtitle: "Siblings reflow while exit fades out",
      pinned: false,
    },
  ]
}

///|
fn web_studio_view(
  m : WebStudioModel,
  stats_fn : () -> @MotionUiDom.DomMotionStats,
) -> @Ui.ViewNode[WebStudioMsg, @Ui.NoEnv] {
  let tab_tr = web_tab_spring()
  let card_tr = web_card_spring()
  let exit_tr = web_exit_ease()
  let st = stats_fn()

  // Top navigation bar with matched_geometry pill + Slow-Mo toggle + WAAPI telemetry
  let scene_names = [
    "Controls & Inspector",
    "Dynamic List & FLIP",
    "Sheets & Toasts",
  ]
  let main_tabs = @UiNative.hstack(spacing=6.0, align=Center, [
    for idx, name in scene_names => {
      let i = idx.to_int()
      let is_active = m.scene == i
      let slot_kids : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = if is_active {
        [
          @UiNative.with_matched_geometry(
            @UiNative.box(
              class="bg-blue-500 rounded-lg px-3 py-1",
              key="studio-tab-pill-\{i}",
              testid="studio-tab-pill",
              [@UiNative.label(name, font_size=13.0, weight=Medium)],
            ),
            "web-studio-main-tab",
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
        "0 main-thread ticks · WAAPI f:\{st.frame_anims} v:\{st.visual_anims} e:\{st.enter_anims} r:\{st.retire_anims}",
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

  let body : @Ui.ViewNode[WebStudioMsg, @Ui.NoEnv] = match m.scene {
    0 => {
      // Scene 1: Controls & Inspector
      let insp_a_extra : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = if m.insp_a_open {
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
                  "Lowered to browser WAAPI KeyframeEffect with zero main-thread stepping.",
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
      let insp_a = @UiNative.pressable(
        on_press=ToggleInspA,
        testid="insp-card-a",
        [
          @UiNative.with_motion(
            @UiNative.box(
              class=if m.insp_a_open {
                "bg-white border border-blue-400 rounded-2xl overflow-hidden p-4 w-full"
              } else {
                "bg-slate-100 border border-slate-200 rounded-xl overflow-hidden p-3 w-full"
              },
              key="insp-card-a-box",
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
          ),
        ],
      )

      let insp_b_extra : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = if m.insp_b_open {
        [
          @UiNative.with_presence(
            @UiNative.vstack(
              spacing=6.0,
              key="insp-b-detail",
              testid="insp-b-detail",
              [
                @UiNative.label(
                  "Concurrent additive WAAPI transforms cap cleanly at 2 per (node, property).",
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
      let insp_b = @UiNative.pressable(
        on_press=ToggleInspB,
        testid="insp-card-b",
        [
          @UiNative.with_motion(
            @UiNative.box(
              class=if m.insp_b_open {
                "bg-white border border-indigo-400 rounded-2xl overflow-hidden p-4 w-full"
              } else {
                "bg-slate-100 border border-slate-200 rounded-xl overflow-hidden p-3 w-full"
              },
              key="insp-card-b-box",
              [
                @UiNative.vstack(
                  spacing=8.0,
                  height=if m.insp_b_open { 86.0 } else { 42.0 },
                  [
                    @UiNative.hstack(align=Center, [
                      @UiNative.label(
                        "Compositor WAAPI & Additive Guard",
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
          ),
        ],
      )

      let swatch_classes = [
        "bg-blue-500 rounded-full w-[28px] h-[28px]",
        "bg-indigo-500 rounded-full w-[28px] h-[28px]",
        "bg-emerald-600 rounded-full w-[28px] h-[28px]",
        "bg-amber-500 rounded-full w-[28px] h-[28px]",
      ]
      let swatch_nodes : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = [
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
        @UiNative.label(
          web_accent_name(m.accent),
          font_size=12.0,
          color=Secondary,
        ),
      )
      let swatches = @UiNative.hstack(spacing=10.0, align=Center, swatch_nodes)

      let accent_preview = @UiNative.with_motion(
        @UiNative.box(
          class=web_accent_card_class(m.accent),
          key="accent-preview-card",
          testid="accent-preview-card",
          [
            @UiNative.vstack(spacing=4.0, [
              @UiNative.label(
                "Accent Surface · \{web_accent_name(m.accent)}",
                font_size=14.0,
                weight=Bold,
              ),
              @UiNative.label(
                "BackgroundColor + BorderColor + CornerRadius lowered to WAAPI",
                font_size=12.0,
              ),
            ]),
          ],
        ),
        card_tr,
        layout=true,
      )

      let status_panel = @UiNative.box(
        class="bg-white border border-slate-200 rounded-2xl p-4",
        [
          @UiNative.vstack(spacing=12.0, align=Stretch, [
            @UiNative.label(
              "WAAPI Compositor Telemetry",
              font_size=14.0,
              weight=Bold,
            ),
            @UiNative.label(
              "All UI transitions compile through MotionLower Hermite fitting into native browser KeyframeEffect animations.",
              font_size=12.0,
              color=Secondary,
            ),
            @UiNative.divider(),
            @UiNative.hstack(align=Center, [
              @UiNative.label("Frame FLIP", font_size=12.0, color=Secondary),
              @UiNative.spacer(grow=true),
              @UiNative.label("\{st.frame_anims}", font_size=13.0, weight=Bold),
            ]),
            @UiNative.hstack(align=Center, [
              @UiNative.label("Visual Channels", font_size=12.0, color=Secondary),
              @UiNative.spacer(grow=true),
              @UiNative.label("\{st.visual_anims}", font_size=13.0, weight=Bold),
            ]),
            @UiNative.hstack(align=Center, [
              @UiNative.label("Presence Enter", font_size=12.0, color=Secondary),
              @UiNative.spacer(grow=true),
              @UiNative.label("\{st.enter_anims}", font_size=13.0, weight=Bold),
            ]),
            @UiNative.hstack(align=Center, [
              @UiNative.label("Retire Exit", font_size=12.0, color=Secondary),
              @UiNative.spacer(grow=true),
              @UiNative.label("\{st.retire_anims}", font_size=13.0, weight=Bold),
            ]),
            @UiNative.divider(),
            @UiNative.label(
              if m.slow_mo {
                "Playback rate: 0.35x (Slow-Mo)"
              } else {
                "Playback rate: 1.0x (Realtime)"
              },
              font_size=12.0,
              color=Secondary,
            ),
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
        @UiNative.vstack(width=280.0, spacing=12.0, align=Stretch, [
          status_panel,
        ]),
      ])
    }
    1 => {
      // Scene 2: Dynamic List & FLIP
      let filter_names = ["All", "Active", "Pinned"]
      let filter_nodes : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = []
      for idx, fname in filter_names {
        let i = idx.to_int()
        let active = m.list_filter == i
        let fkids : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = if active {
          [
            @UiNative.with_matched_geometry(
              @UiNative.box(
                class="bg-indigo-500 rounded-md px-3 py-1",
                key="list-filter-pill-\{i}",
                testid="list-filter-pill",
                [@UiNative.label(fname, font_size=12.0, weight=Medium)],
              ),
              "web-studio-list-filter",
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

      let task_nodes : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = []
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
          if m.sheet_open {
            "Close Inspector Sheet"
          } else {
            "Open Inspector Sheet"
          },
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

      let sheet_area : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = []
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
                            "Web Inspector Sheet",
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
                          "Spring Grow(scale=0.94) + Fade enter, delayed WAAPI retire on dismiss.",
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

      let toast_nodes : Array[@Ui.ViewNode[WebStudioMsg, @Ui.NoEnv]] = []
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
pub fn web_showcase_app(
  stats_fn : () -> @MotionUiDom.DomMotionStats,
  on_slow_mo : (Bool) -> Unit,
) -> @Ui.UiComp[Unit, WebStudioModel, WebStudioMsg, @Ui.NoEnv] {
  @UiNative.component(
    "WebMotionShowcaseStudio",
    init=fn(ctx) {
      ctx.set({
        scene: 0,
        slow_mo: false,
        insp_a_open: false,
        insp_b_open: false,
        accent: 0,
        list_filter: 0,
        tasks: web_initial_tasks(),
        next_task_id: 4,
        sheet_open: false,
        toasts: [],
        next_toast_id: 1,
      })
    },
    update=fn(ctx, msg) {
      let m = ctx.model()
      match msg {
        SelectScene(s) => ctx.set({ ..m, scene: s })
        ToggleSlowMo => {
          let next = !m.slow_mo
          on_slow_mo(next)
          ctx.set({ ..m, slow_mo: next })
        }
        ToggleInspA => ctx.set({ ..m, insp_a_open: !m.insp_a_open })
        ToggleInspB => ctx.set({ ..m, insp_b_open: !m.insp_b_open })
        SetAccent(a) => ctx.set({ ..m, accent: a })
        SetListFilter(f) => ctx.set({ ..m, list_filter: f })
        AddTask => {
          let id = m.next_task_id
          let next_tasks : Array[WebTask] = [
            {
              id,
              title: "New Spring Task #\{id}",
              subtitle: "Inserted with Pop(scale=0.94) + sibling FLIP",
              pinned: false,
            },
          ]
          for t in m.tasks {
            next_tasks.push(t)
          }
          ctx.set({ ..m, tasks: next_tasks, next_task_id: id + 1 })
        }
        TogglePinTask(tid) => {
          let pinned_list : Array[WebTask] = []
          let unpinned_list : Array[WebTask] = []
          for t in m.tasks {
            let updated = if t.id == tid {
              { ..t, pinned: !t.pinned }
            } else {
              t
            }
            if updated.pinned {
              pinned_list.push(updated)
            } else {
              unpinned_list.push(updated)
            }
          }
          for t in unpinned_list {
            pinned_list.push(t)
          }
          ctx.set({ ..m, tasks: pinned_list })
        }
        RemoveTask(tid) =>
          ctx.set({ ..m, tasks: m.tasks.filter(fn(t) { t.id != tid }) })
        ToggleSheet => ctx.set({ ..m, sheet_open: !m.sheet_open })
        PushToast => {
          let id = m.next_toast_id
          let next_toasts : Array[WebToast] = [
            {
              id,
              title: "WAAPI Notification #\{id}",
              detail: "Slide(dy=-12) enter · additive compositor stack",
            },
          ]
          for t in m.toasts {
            next_toasts.push(t)
          }
          ctx.set({ ..m, toasts: next_toasts, next_toast_id: id + 1 })
        }
        DismissTopToast => {
          let next_toasts : Array[WebToast] = []
          for i in 1..<m.toasts.length() {
            next_toasts.push(m.toasts[i])
          }
          ctx.set({ ..m, toasts: next_toasts })
        }
      }
    },
    view=fn(_ctx, m) { web_studio_view(m, stats_fn) },
  )
}
