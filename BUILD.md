# Building & Verifying `mbt-motion`

## Prerequisites

- MoonBit toolchain (`moon` in `PATH` or `~/.moon/bin`)
- macOS with Xcode Command Line Tools (for `opraying/motion-apple` and `opraying/motion-ui-native`)
- Workspace mounts configured in `moon.work` (including `vendor/mbt-objc2`, `vendor/mbt-ui-native`, etc.)

Optionally source the environment helper before running commands manually:

```bash
source scripts/setup-env.sh
```

## Quick Commands

| Command | What it runs |
| --- | --- |
| `./scripts/check-tree.sh` | Verifies package `@Pkg.` imports vs `moon.pkg`, zero FFI in root `opraying/motion`, and clean PascalCase Git index |
| `./scripts/motion-build.sh check` | Single-process `moon check --deny-warn` on `native` (all 3 modules) and `js` (root module), plus `moon info` interface generation |
| `./scripts/motion-build.sh test` | Runs unit tests on `opraying/motion` (`native` + `js`), `apple/MotionCa` (including frozen-clock `< 0.01` CA parity tests), `apple/cmd/MotionPreview`, and `hosts/ui-native/MotionUiNative` |
| `./scripts/motion-build.sh verify` | Runs `apple/cmd/MotionVerify --verify` Core Animation `presentation_layer` frame-by-frame parity verifier |
| `./scripts/motion-build.sh uidemo -- --verify-motion` | Runs headless offscreen AppKit `MotionUiDemo` verifying FLIP residuals, visual transitions, `matched_geometry` tab pill, `with_presence`/`retire` teardown, and 0 main-thread frame ticks |
| `./scripts/motion-build.sh uidemo -- --snapshot out.png --toggle --save --at 0.5` | Captures an offscreen PNG snapshot of `MotionUiDemo` |
| `./scripts/ci.sh` | Runs the complete 5-gate CI pipeline end to end |

## Target Matrix

- **Root module (`opraying/motion`)**: `native+js`, zero FFI (`MotionCore`, `MotionCurve`, `Motion`, `MotionSvg`, `MotionLower`, `MotionUi`, `MotionWidget`, `examples/MotionExamples`, `cmd/MotionCli`, `bench/MotionBench`).
- **Apple backend (`opraying/motion-apple`)**: `native` macOS (`apple/MotionCa`, `apple/cmd/MotionVerify`, `apple/cmd/MotionPreview`, `apple/bench/MotionCaBench`, `apple/spike/MotionSpike`).
- **Web backend (`opraying/motion-web`)**: `js` browser/WAAPI (`web/MotionWaapi`).
- **UI-Native bridge (`opraying/motion-ui-native`)**: `native+js` (`hosts/ui-native/MotionUiNative` on macOS, `hosts/ui-native/MotionUiSampler` on `native+js`, `hosts/ui-native/MotionUiDom` on `js`, `hosts/ui-native/examples/MotionUiDemo` on macOS).
