// Writes conformance fixtures for core/: each scene's IR plus motionir's
// frame values at sampled times, evaluated with no inputs and no events.
// Usage (from the motionir checkout): bun ../mbt-motion/scripts/fixtures.ts
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { cubic, easing, hex, keys, scene, time, type Scene } from "../../motionir/src/index.ts";
import { frameOf } from "../../motionir/src/motion.ts";
import { launch } from "../../motionir/examples/launch.ts";
import { demo as checkout } from "../../motionir/examples/checkout.ts";
import { demo as deploy } from "../../motionir/examples/deploy.ts";

const out = join(dirname(new URL(import.meta.url).pathname), "..", "core", "fixtures");

const nested = scene({ size: [400, 300], duration: 5 }, (s) => {
  const outer = s.span("outer", { start: 0.5, duration: 3 });
  const middle = s.span("middle", { start: 0.5, duration: 1.5, parent: outer });
  const inner = s.span("inner", { start: 0.25, duration: 0.5, parent: middle });
  s.rect("box", {
    size: [60, 40],
    fill: keys(middle, [-0.5, hex("#ff0000")], [0.75, hex("#00ff00"), easing.inOut], [2, hex("#0000ff")]),
    offset: keys(middle, [0, [50, 50], easing.out], [1.5, [350, 250]]),
    rotate: keys(inner, [0.1, 0, cubic(0.2, 0.9, 0.3, 1.4)], [0.4, 90]),
    radius: keys(outer, [1, 0], [2, 18, easing.step], [2.5, 4]),
  });
  s.ellipse("dot", {
    size: keys(inner, [0, [10, 10], easing.back], [0.5, [40, 24]]),
    offset: [200, 150],
    fill: hex("#333333"),
    stroke: { width: keys(outer, [0, 1], [3, 6]), color: hex("#ff8800") },
    visible: keys(middle, [0, false], [0.01, true], [1.2, false]),
  });
});

const looping = scene({ size: [400, 300], duration: 6 }, (s) => {
  const window = s.span("window", { start: 1, duration: 4 });
  const spin = s.loop("spin", { period: 1.2, parent: window });
  const pulse = s.span("pulse", { start: 0.2, duration: 0.6, parent: spin });
  const free = s.loop("free", { period: 0.7 });
  s.group(
    "orbit",
    (g) => {
      g.ellipse("planet", {
        size: [30, 30],
        offset: keys(spin, [0, [80, 0], easing.inOut], [0.6, [-80, 0], easing.inOut], [1.2, [80, 0]]),
        scale: keys(pulse, [0, [1, 1], easing.out], [0.3, [1.6, 0.6]], [0.6, [1, 1]]),
        fill: hex("#2266ff"),
      });
      g.rect("moon", {
        size: [12, 12],
        offset: [0, 60],
        rotate: keys(free, [0, 0], [0.7, 360]),
        fill: keys(free, [0, hex("#ffffff")], [0.35, hex("#ffcc00"), easing.step], [0.7, hex("#ffffff")]),
      });
    },
    { offset: [200, 150], rotate: keys(window, [0, 0, easing.inOut], [4, 180]) },
  );
});

const composed = scene({ size: [480, 320], duration: 4 }, (s) => {
  const mode = s.choice("mode", ["calm", "loud", "off"], { initial: "loud", transition: 0.3 });
  const dial = s.range("dial", { min: 0, max: 2, initial: 1.25 });
  const intro = s.span("intro", { start: 0.25, duration: 2 });
  const late = s.span("late", { start: 1.5, duration: 2, parent: dial });
  s.group(
    "outer",
    (g) => {
      g.group(
        "inner",
        (h) => {
          h.rect("card", {
            size: mode.match({ calm: [80, 50], loud: keys(intro, [0, [80, 50], cubic(0.1, 0.7, 0.4, 1)], [1.5, [140, 90]]) }),
            radius: mode.match({ calm: 4, loud: 12 }, { default: 0 }),
            fill: mode.match({ calm: hex("#88aa88"), loud: keys(intro, [0, hex("#ff3366")], [2, hex("#3366ff80")]) }),
            stroke: { width: 3, color: mode.match({ off: hex("#000000") }) },
            opacity: keys(intro, [0, 0.2, easing.out], [1, 0.9]),
          });
          h.text("label", {
            content: keys(time, [0, "ready"], [1, "set", easing.step], [2.5, "go!"]),
            offset: [0, 70],
            fontSize: 18,
            fill: hex("#111111"),
            visible: mode.is("loud", "calm"),
          });
          h.path("tick", {
            points: [[-10, 0], [-2, 8], [12, -10]],
            stroke: { width: 2, color: hex("#00aa55") },
            offset: keys(dial, [0, [0, -60]], [2, [40, -60]]),
            rotate: keys(late, [0, 0], [2, 45]),
          });
        },
        { scale: keys(intro, [0, [0.5, 1.5], easing.inOut], [2, [1.25, 0.8]]), rotate: keys(intro, [0, -30], [2, 30]), opacity: 0.8 },
      );
    },
    { offset: keys(time, [0, [160, 160], easing.out], [3, [320, 160]]), opacity: keys(time, [0, 1], [2, 0.5], [3, 1]), scale: [1.2, 1.2] },
  );
});

const scenes: ReadonlyArray<readonly [string, Scene]> = [
  ["launch", launch],
  ["checkout", checkout.scene],
  ["deploy", deploy.scene],
  ["nested-spans", nested],
  ["loop-in-span", looping],
  ["composed", composed],
];

const samplesFor = (duration: number): number[] => {
  const end = Math.max(duration, 1) + 0.5;
  const times = Array.from({ length: 30 }, (_, i) => (i * end) / 29);
  return [...times, 0.5, 1, 1.25, 2].sort((a, b) => a - b);
};

mkdirSync(out, { recursive: true });
for (const [name, sc] of scenes) {
  const ir = sc.ir;
  const samples = samplesFor(ir.duration).map((t) => {
    const frame = frameOf(ir, { time: t, inputs: {}, events: [] });
    const nodes: Record<string, unknown> = {};
    for (const id of Object.keys(ir.nodes)) {
      const n = frame.node(id);
      nodes[id] = {
        local: n.local,
        world: n.world,
        localOpacity: n.localOpacity,
        opacity: n.opacity,
        visible: n.visible,
        size: n.size,
        fill: n.fill,
        radius: n.radius,
        strokeWidth: n.stroke.width,
        strokeColor: n.stroke.color,
        content: n.content ?? null,
      };
    }
    return { t, nodes };
  });
  writeFileSync(join(out, `${name}.json`), JSON.stringify({ name, scene: ir, samples }));
  console.log(`${name}: ${Object.keys(ir.nodes).length} nodes, ${samples.length} samples`);
}
