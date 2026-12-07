///|
priv struct DomDemoModel {
  expanded : Bool
  active_tab : Int32
  show_banner : Bool
}

///|
priv enum DomDemoMsg {
  ToggleExpand
  SelectTab(Int32)
  ToggleBanner
}

///|
fn dom_demo_app() -> @Ui.UiComp[Unit, DomDemoModel, DomDemoMsg, @Ui.NoEnv] {
  @UiNative.component(
    "DomMotionE2E",
    init=fn(ctx) {
      ctx.set({ expanded: false, active_tab: 0, show_banner: false })
    },
    update=fn(ctx, msg) {
      let m = ctx.model()
      match msg {
        ToggleExpand => ctx.set({ ..m, expanded: !m.expanded })
        SelectTab(i) => ctx.set({ ..m, active_tab: i })
        ToggleBanner => ctx.set({ ..m, show_banner: !m.show_banner })
      }
    },
    view=fn(_ctx, m) {
      let tr = @UiNative.anim_timing(duration_ms=200.0, easing=EaseOut)
      let tabs = @UiNative.hstack(spacing=40.0, [
        for idx in 0..<2 => {
          let i = idx.to_int()
          let inner : Array[@Ui.ViewNode[DomDemoMsg, @Ui.NoEnv]] = if m.active_tab ==
            i {
            [
              @UiNative.with_matched_geometry(
                @UiNative.box(
                  class="w-[60px] h-[24px] bg-blue-500 rounded-md",
                  key="pill-\{i}",
                  testid="tab-pill",
                  [@UiNative.label("Tab \{i}")],
                ),
                "dom-pill",
                transition=tr,
              ),
            ]
          } else {
            []
          }
          @UiNative.vstack(width=80.0, key="tab-slot-\{i}", inner)
        }
      ])
      let card = @UiNative.with_motion(
        @UiNative.box(
          class=if m.expanded {
            "bg-blue-500 rounded-xl opacity-100 p-4"
          } else {
            "bg-slate-700 rounded-md opacity-80 p-2"
          },
          key="flip-card",
          testid="flip-card",
          [
            @UiNative.vstack(
              height=if m.expanded { 96.0 } else { 40.0 },
              [@UiNative.label("Card")],
            ),
          ],
        ),
        tr,
        layout=true,
      )
      let kids : Array[@Ui.ViewNode[DomDemoMsg, @Ui.NoEnv]] = [tabs, card]
      if m.show_banner {
        kids.push(
          @UiNative.with_presence(
            @UiNative.box(
              class="bg-emerald-600 rounded-lg p-2",
              key="presence-banner",
              testid="presence-banner",
              [@UiNative.label("Banner")],
            ),
            enter=Pop(scale=0.88),
            exit=Fade,
            transition=@UiNative.anim_timing(duration_ms=120.0, easing=Linear),
          ),
        )
      }
      @UiNative.vstack(spacing=10.0, padding=@UiNative.Insets::all(12.0), kids)
    },
  )
}

///|
test "DomMotion headless JS delegation: MotionOps counters, idempotent retire fallback, and zero main-thread ticks" {
  let host = @UiNativeTesting.MockNativeHost::new(
    viewport_w=440.0,
    viewport_h=520.0,
  )
  let dm = @MotionUiDom.DomMotion::new(
    fn(_id, _ch) { None },
    resolve_frame=fn(id) { host.frame_of(id) },
  )
  let base = host.host_ops()
  let ops = @UiNativeReconciler.HostOps::make(
    root_node=base.root_node,
    create_node=base.create_node,
    insert_before=base.insert_before,
    detach_node=base.detach_node,
    destroy_node=base.destroy_node,
    set_prop=base.set_prop,
    set_listener=base.set_listener,
    run_host_effect=base.run_host_effect,
    set_window_title=base.set_window_title,
    commit=base.commit,
    engine_layout=base.engine_layout,
    viewport_size=base.viewport_size,
    titlebar_safe_insets=base.titlebar_safe_insets,
    measure_leaf=base.measure_leaf,
    set_frame=base.set_frame,
    set_scroll_content_size=base.set_scroll_content_size,
    set_scroll_offset=base.set_scroll_offset,
    bring_to_front=base.bring_to_front,
    set_popover_frame=base.set_popover_frame,
    apply_visuals=base.apply_visuals,
    apply_layout=base.apply_layout,
    set_tracked_states=base.set_tracked_states,
    custom_views=base.custom_views,
    motion=dm.motion_ops(),
  )
  let root = @UiNativeReconciler.mount_root(ops, dom_demo_app(), ())
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())

  // 1. FLIP + visuals
  root.send(ToggleExpand)
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())
  let st1 = dm.stats()
  assert_true(st1.frame_anims > 0, msg="expected frame_anims > 0, got \{st1}")
  assert_true(st1.visual_anims > 0, msg="expected visual_anims > 0, got \{st1}")

  // 2. matched_geometry cross-container tab switch
  let before_tab = dm.stats().frame_anims
  root.send(SelectTab(1))
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())
  assert_true(dm.stats().frame_anims > before_tab)

  // 3. presence enter + headless idempotent retire fallback (finalize runs once, node destroyed)
  root.send(ToggleBanner)
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())
  assert_true(dm.stats().enter_anims > 0)

  let destroyed_before = host.destroyed_count()
  root.send(ToggleBanner)
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())
  assert_true(dm.stats().retire_anims > 0)
  assert_true(host.destroyed_count() > destroyed_before)

  // Playback rate delegation (Slow-Mo 0.35x -> 1.0x)
  assert_eq(dm.playback_rate(), 1.0)
  dm.set_playback_rate(0.35)
  assert_eq(dm.playback_rate(), 0.35)
  dm.set_playback_rate(1.0)
  assert_eq(dm.playback_rate(), 1.0)

  // Direct retire_node idempotence check
  let direct_calls : Ref[Int] = { val: 0 }
  let mops = dm.motion_ops()
  ignore(
    (mops.retire_node)(
      999,
      Fade,
      @UiNative.anim_timing(duration_ms=100.0, easing=Linear),
      fn() { direct_calls.val = direct_calls.val + 1 },
    ),
  )
  assert_eq(direct_calls.val, 1)
}
