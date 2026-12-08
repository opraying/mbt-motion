# Building & Verifying `mbt-motion`

## Prerequisites

- MoonBit toolchain (`moon` in `PATH` or `~/.moon/bin`)
- macOS with Xcode Command Line Tools (for `MotionCa` and Apple tools)
- Workspace mounts configured in `moon.work` (`vendor/mbt-objc2`, `vendor/mbt-js`)

Optionally source the environment helper before running commands manually:

```bash
source scripts/setup-env.sh
```

## Quick Commands

| Command | What it runs |
| --- | --- |
| `./scripts/check-tree.sh` | Verifies package `@Pkg.` imports vs `moon.pkg`, zero FFI in root `opraying/motion`, and clean PascalCase Git index |
| `./scripts/motion-build.sh check` | Single-process `moon check --deny-warn` on `native` and `js` for unified `opraying/motion`, plus `moon info` interface generation |
| `./scripts/motion-build.sh test` | Runs unit tests on pure packages (`native` + `js`), `MotionCa` (including frozen-clock `< 0.01` CA parity tests), `apple/cmd/MotionPreview`, and `MotionWaapi` |
| `./scripts/motion-build.sh verify` | Runs `apple/cmd/MotionVerify --verify` Core Animation `presentation_layer` frame-by-frame parity verifier |
| `./scripts/ci.sh` | Runs the complete 4-gate CI pipeline end to end |

## Target Matrix (Unified `opraying/motion` Module)

- **Core zero-FFI packages (`native+js`)**: `MotionCore`, `MotionCurve`, `Motion`, `MotionSvg`, `MotionLower`, `MotionUi`, `MotionWidget`, `examples/MotionExamples`, `cmd/MotionCli`, `bench/MotionBench`.
- **Apple backend (`native`, `opraying/objc2`)**: `MotionCa` (+ dev tools `apple/cmd/MotionVerify`, `apple/cmd/MotionPreview`, `apple/bench/MotionCaBench`, `apple/spike/MotionSpike`).
- **Web backend (`js`, `opraying/js`)**: `MotionWaapi`.
- **UI-Native host bridges**: Live in `opraying/ui-native` (`UiMotionAppKit`, `UiMotionUIKit`, `UiMotionSampler`, `UiMotionDom`, `examples/motion_demo`, `examples/motion_web_demo`) to keep the dependency DAG acyclic.
