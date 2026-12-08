///|
priv struct DemoModel {
  expanded : Bool
  active_tab : Int32
  show_banner : Bool
}

///|
priv enum DemoMsg {
  ToggleExpand
  SelectTab(Int32)
  ToggleBanner
}

///|
fn demo_app() -> @Ui.UiComp[Unit, DemoModel, DemoMsg, @Ui.NoEnv] {
  @UiNative.component(
    "SamplerMotionE2E",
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
      let tr = @UiNative.anim_timing(duration_ms=200.0, easing=Linear)
      let tabs = @UiNative.hstack(spacing=40.0, [
        for idx in 0..<2 => {
          let i = idx.to_int()
          let inner : Array[@Ui.ViewNode[DemoMsg, @Ui.NoEnv]] = if m.active_tab ==
            i {
            [
              @UiNative.with_matched_geometry(
                @UiNative.box(
                  class="w-[60px] h-[24px] bg-blue-500 rounded-md",
                  key="pill-\{i}",
                  testid="tab-pill",
                  [@UiNative.label("Tab \{i}")],
                ),
                "sampler-pill",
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
      let kids : Array[@Ui.ViewNode[DemoMsg, @Ui.NoEnv]] = [tabs, card]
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
      kids.push(
        @UiNative.with_motion(
          @UiNative.box(
            class="bg-slate-100 rounded-md p-2",
            key="sibling-footer",
            testid="sibling-footer",
            [@UiNative.label("Footer")],
          ),
          tr,
          layout=true,
        ),
      )
      @UiNative.vstack(spacing=10.0, padding=@UiNative.Insets::all(12.0), kids)
    },
  )
}

///|
test "SamplerMotion E2E over UiNativeReconciler: FLIP, visuals, matched_geometry, and delayed retire on native+js" {
  let host = @UiNativeTesting.MockNativeHost::new(
    viewport_w=440.0,
    viewport_h=520.0,
  )
  let sm = @MotionUiSampler.SamplerMotion::new(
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
    motion=sm.motion_ops(),
  )
  let root = @UiNativeReconciler.mount_root(ops, demo_app(), ())
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())

  // 1. FLIP residual + visual transition on card expand
  root.send(ToggleExpand)
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())
  let st1 = sm.stats()
  assert_true(st1.frame_anims > 0, msg="expected frame_anims > 0, got \{st1}")
  assert_true(st1.visual_anims > 0, msg="expected visual_anims > 0, got \{st1}")
  assert_true(sm.has_active())
  // Step halfway and then to completion
  let mid_updates = sm.step(0.1)
  assert_true(mid_updates.length() > 0)
  ignore(sm.step(0.15))
  assert_false(sm.has_active())

  // 2. Cross-container matched_geometry tab pill slide
  let frames_before_tab = sm.stats().frame_anims
  root.send(SelectTab(1))
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())
  assert_true(sm.stats().frame_anims > frames_before_tab)
  assert_true(sm.has_active())
  let tab_mid = sm.step(0.1)
  assert_true(tab_mid.length() > 0)
  ignore(sm.step(0.15))
  assert_false(sm.has_active())

  // 3. Presence enter + delayed retire physical destroy
  root.send(ToggleBanner)
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())
  assert_true(sm.stats().enter_anims > 0)
  assert_true(host.node_by_testid("presence-banner") is Some(_))
  // Settle enter animation
  ignore(sm.step(0.5))
  assert_false(sm.has_active())

  // Unmount banner -> delayed retire keeps physical node alive until exit animation settles
  let destroyed_before = host.destroyed_count()
  root.send(ToggleBanner)
  root.flush()
  root.relayout()
  assert_false(root.has_active_animations())
  assert_true(sm.stats().retire_anims > 0)
  assert_true(sm.has_active())
  // Mid-exit (0.06s < 0.12s): exit animation still running, physical node not yet destroyed
  let exit_mid = sm.step(0.06)
  assert_true(exit_mid.length() > 0)
  assert_eq(host.destroyed_count(), destroyed_before)
  // Finish exit (total 0.20s > 0.12s): finalize fires -> physical node destroyed in MockNativeHost
  ignore(sm.step(0.14))
  assert_true(host.destroyed_count() > destroyed_before)
  // Settle any sibling FLIP tracks and assert 0 active animations everywhere
  ignore(sm.step(0.25))
  assert_false(sm.has_active())
  assert_false(root.has_active_animations())
}
