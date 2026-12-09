# Web 动画库调研：anime.js v4 及同类，对 mbt-motion Web 栏 / WAAPI 的借鉴

调研日期 2026-12-08。只做调研，不改代码。
对象：anime.js v4（juliangarnier/anime，dist 标 v4.5.0）、Motion（motion.dev，原 Motion One）、GSAP 3.13。

## 0. 先对齐我们这边的两条 Web 路径

| 路径                                              | 现状                                                                                                                                                 | 对应库里的哪条路                                        |
| ------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- |
| Preview 右栏（`apple/cmd/MotionPreview/web.mbt`） | MoonBit 每帧算 `Frame` → JSON → WKWebView 里 Canvas2D 画。**逐帧 sampler**，不是 WAAPI                                                               | anime JS 引擎 / GSAP：主线程逐帧写值                    |
| Face B（`MotionWaapi`）                           | `Change` → `lower_to_waapi_plans` → `Element.animate()`，`composite: add/replace`，spring 经 `MotionLower.fit`+`subdivide` 变成多关键帧 + 分段 cubic | anime `waapi.animate()` / Motion mini：交给浏览器合成器 |

anime 自己也把这两条路分开，并在文档里写明各自适用场景（见 §1）。

## 1. anime.js v4 怎么驱动动画

- **两套引擎，同一套写法。**
  - JS 引擎 `animate()`：全局单例 `engine`（继承 `Clock`，浏览器里用 RAF），所有 Timer / Animation / Timeline 挂在双向链表上，可用 `priority` 排执行顺序。每个属性是一个 `Tween`。能驱动 DOM、SVG 属性、普通 JS 对象、canvas/WebGL。
  - `waapi.animate()`（约 3KB，JS 版约 10KB）：包一层原生 `Element.animate()`。
  - 官方建议：主线程忙、包体敏感、复杂 CSS 值（矩阵、颜色函数）时优先 WAAPI；目标 > 500、canvas/WebGL、SVG/DOM 属性、复杂 timeline/keyframe、需要更多控制和回调时用 JS 版。
  - 这和我们的 **Plan/Live（CA 原生）vs Sampled** 拆分是同一个思路：**能交给系统合成器的就交出去，交不出去的才逐帧算。**
- **Timeline**：`createTimeline()`，`.add(target, params, position)`，`label(name, pos)`，`seek(time | label, muteCallbacks)`，`sync(otherTimeline)` 把子 timeline 并进来。GSAP 的 `seek` / `progress` / label 是同一类模型。
- **Stagger**：`stagger(ms, {from, grid})` 作为 delay 的函数值。
- **Spring**：`spring({bounce, duration})`（感知参数，用 Apple SwiftUI 弹簧模型换算）或 `spring({stiffness, damping, mass, velocity})`，作为 `ease` 传入，并用弹簧的稳定时长覆盖 duration。文档提到 5.0 新增 `stretch(duration)`。
  - WAAPI 路径：spring 和任意 JS easing 会被转成 CSS `linear()` 缓动字符串，由浏览器离主线程播放。Motion 也是这么做的（采样 spring → `generateLinearEasing` → `linear()`）。
- **Transform 拆分**：WAAPI 不能单独动画 `transform` 里的 x/y/rotate/scale，anime 用 `CSS.registerProperty` 注册 `--translateX` 等自定义属性，再写 `transform: translateX(var(--translateX))`。**anime 文档自己注明：individual transforms 不能硬件加速。**
- **叠加（composition）**：`replace`（默认）/ `none` / `blend`。`blend` 是 JS 引擎里的加法叠加，只适合简单数值 transform；不支持多关键帧、颜色、`reverse()`、loop、alternate，而且为了叠加会改写原动画的 from/to，反向播放时会跳。
- **SVG**：
  - `svg.morphTo(target, precision=.33)`：用 `getTotalLength` / `getPointAtLength` 按弧长把两条路径重采样成**折线**（只有 M/L），点数 = `ceil(length * precision)`，然后逐点插值写回 `d`/`points`。`precision=0` 时直接插值原始属性。
  - `svg.createDrawable()`：暴露 `draw: "start end"`（0..1），底层用 stroke-dasharray/offset 实现描边绘制，相当于我们的 trim。
  - `svg.createMotionPath()`：沿路径运动。

## 2. 同类库简记

- **Motion（motion.dev）**：混合引擎，mini 版（约 3KB）走 WAAPI，hybrid 版（约 22KB）在 RAF 与 WAAPI 之间切换。亮点是把 spring / 自定义 easing 编成 CSS `linear()`，让合成器播放弹簧。对 Face B 最有参考价值。
- **GSAP**：2025-04-30 起全部免费（含原 Club 的 MorphSVG、DrawSVG）。timeline + label + seek 的成熟范本。注意 `gsap.ticker.lagSmoothing`（默认开启：卡顿超过 500ms 时把这一帧的时间增量压到 33ms）——它会**故意让时间变慢**来掩盖卡顿，和我们「确定性时钟、对拍」的目标相反。

## 3. 值得借鉴

1. **Spring / 自定义缓动 → CSS `linear()`**（anime WAAPI、Motion mini 都这么做）。
   `MotionWaapi` 现在用 `fit`+`subdivide` 生成多关键帧 + 分段 cubic。可以加一条 `linear()` 方案：两点关键帧 + 一条 `linear(...)` effect easing，由 spring 进度曲线采样得到。好处是 plan 更小、浏览器直接插值；要注意 `linear()` 的采样密度随 duration 增长（Motion 的文章提到约每秒固定点数）。
2. **明确的「WAAPI vs JS」能力表**：anime 把哪些属性能进 WAAPI、哪些必须 JS 写清楚。我们可以做一张 **Web 目标报告**：每个 channel 标 WAAPI（合成器）/ JS-SVG / Canvas2D / 不支持，和 CA 侧的 Plan/Live/Sampled 报告对齐。
3. **trim ↔ `createDrawable` 的 `draw: "start end"`**：语义和我们的 `trim (start, end)` 一致。Web 端 Canvas2D 没有 strokeStart/End，但可以用 `setLineDash` + `lineDashOffset` 模拟：dash = `[0, start*L, (end-start)*L, L]`。SVG 则用 `pathLength=1` + dasharray。
4. **可 seek 的 timeline + label**：Preview 的 scrubber 已经是 seek。可借鉴 label（例如状态切换点、事件点）作为 scrubber 刻度，并让 MotionQuery 的区间边界成为 label。
5. **morph 的兜底策略**：anime 按弧长重采样成折线，适合拓扑不同的形状。我们 `Path::compatible` 保留 cubic、对齐段数，**质量更好，应作为主方案**；只有无法对齐时才考虑弧长重采样兜底。

## 4. 不要照搬

- **不要把 anime/GSAP 的 JS 引擎当 Face A 的 Web 运行时。** Face A 的真相源是我们的 Scene/Player（确定性 `frame(t)`），Web 端只负责画。引入第三方引擎会产生第二套时钟和插值，破坏对拍。
- **不要用 anime 的折线 morph 替换我们的 cubic 兼容化。**
- **不要用 `CSS.registerProperty` 拆 transform 来模拟 CA 的 position/rotation/scale 分通道**：anime 自己说这样不能硬件加速；而且我们的 Face A 几何是 layer 矩阵，不是 CSS transform 列表。
- **不要照搬 anime `blend` 的叠加语义**（会改写 from/to、反向会跳）。我们的 Face B `Residual`（残差 → 0，多条相加）+ 超过 2 条折叠成 `FromPresentation`，语义更清楚。
- **不要用 GSAP 的 lagSmoothing 这类「改时间掩盖卡顿」**：会破坏确定性。
- **WAAPI 不能动画 SVG path `d`（稳定版 Safari）**：CSS `d` 目前只在 Safari Technology Preview 可用。Face A 的路径 morph 在 Web 上只能逐帧写（JS 写属性或 Canvas2D 重建 Path2D）。

## 5. 我们 Web 栏现在的具体差异（读代码所得，交给绘制/布局那边）

`frame_json` 没有序列化、JS painter 也没有处理的 `NodeFrame` 字段：

| 字段                                  | CA 侧                                                                                          | Web 侧                                                  | 可见后果                                                                                        |
| ------------------------------------- | ---------------------------------------------------------------------------------------------- | ------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| `tint`                                | `MotionCa/values.mbt` 乘进颜色（`c * tint`）；replicator 的 `color + i*color_step` 也进 `tint` | 未传                                                    | **like-button 彩带是白色**：dot/spark 的 fill 是 `0xFFFFFF`，粉色/琥珀色来自 replicator 的 tint |
| `trim`                                | CAShapeLayer `strokeStart/strokeEnd`                                                           | JSON 里有，JS 没用                                      | trim / 描边绘制类（checkmark、progress-ring、loader）Web 上整条描边都显示                       |
| `dashes`, `dash_phase`                | 有                                                                                             | 未传                                                    | lab 的虚线不一致                                                                                |
| `cap`, `join`                         | 有                                                                                             | 未传                                                    | 端点/拐角形状不同                                                                               |
| `TextStyle`（font/size/weight/align） | CoreText 测量、按 align 摆放                                                                   | JS 用 `(sz[1])*0.72 px -apple-system`，左对齐、垂直居中 | 文字大小/位置/对齐不一致，可能加剧截断                                                          |

另外，`web_wbtest.mbt` 只比较 **MoonBit 侧的 metrics 与 core Frame**，不看 JS 画出来的像素，所以上面这些漏传它抓不到。

## 6. 下一步实验（按性价比）

1. **补齐 Frame JSON 的绘制输入**：加 `tint`（或在 MoonBit 侧直接把 tint 乘进 fill/stroke/gradient/shadow 再传）、`dashes`、`dash_phase`、`cap`、`join`、`TextStyle`；JS painter 实现 trim（lineDash 模拟）。先看 like-button 彩带和 checkmark。
2. **像素级确定性对拍**：固定时刻 t，CA 侧 `--snapshot` 与 WebKit canvas（`canvas.toDataURL` 或截 WKWebView）各出一张图，逐像素 diff，按 example × 时刻出表。这一步能抓到第 5 节这类「输入漏传 / JS 没实现」。
3. **Web 目标报告**：列出 Lower channel（Position…AffineTransform、StrokeStart/End、Dashes、Gradient、Words…）在 WAAPI / JS-SVG / Canvas2D 上的支持情况，和 CA 的 Plan/Live/Sampled 并列。
4. **Face B：spring → `linear()` easing spike**：同一条 spring，比较 `linear()` 方案与现有多关键帧方案的误差和关键帧数量，并确认 WKWebView 里 `linear()` 可用、且 transform/opacity 走合成器。
5. **Face B 叠加对拍**：WAAPI `composite: 'add'` 的残差叠加 vs CA additive，在连续打断下比较 presentation 值（我们已有 2 条上限折叠规则）。

## 参考

- anime WAAPI 适用场景：https://animejs.com/documentation/web-animation-api/when-to-use-waapi
- anime spring：https://animejs.com/documentation/easings/spring
- anime WAAPI spring/custom easing → linear()：https://animejs.com/documentation/web-animation-api/improvements-to-the-web-animation-api/spring-and-custom-easings/
- anime individual transforms（注明不能硬件加速）：https://animejs.com/documentation/web-animation-api/improvements-to-the-web-animation-api/individual-css-transforms/
- anime composition：https://animejs.com/documentation/animation/tween-parameters/composition/
- anime morphTo：https://animejs.com/documentation/svg/morphto
- anime createDrawable：https://animejs.com/documentation/svg/createdrawable/
- Motion 对 WAAPI 的改进：https://motion.dev/docs/improvements-to-the-web-animations-api-dx
- Motion：用 linear() 让 GSAP easing 走硬件加速：https://motion.dev/magazine/how-to-use-your-favourite-gsap-easings-with-waapi
- GSAP 免费：https://webflow.com/updates/gsap-becomes-free
- WebKit CSS d：https://caniuse.com/mdn-css_properties_d
