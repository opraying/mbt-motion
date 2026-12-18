# motion (`mbt-motion`)

Declarative vector scene/state-machine engine, closed-form spring & adaptive Hermite curve fitter, and compositor-first UI transition lowering for MoonBit — published as a **single multi-package module** `opraying/motion` (matching `opraying/ui-native`'s layout). Pure MoonBit core packages run on `native+js` with zero FFI; platform compositor backends (`MotionCa`, `MotionWaapi`) lower UI transitions onto Core Animation or WAAPI with zero main-thread per-frame stepping. Higher-level `opraying/ui-native` host bridges (`UiMotionAppKit`, `UiMotionUIKit`, `UiMotionDom`, `UiMotionSampler`) live in `opraying/ui-native` so the Layer 2 -> Layer 1 DAG stays acyclic.

## Layout

| Path                                                                                                            | Role                                                                                                                                                                 |
| --------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `MotionCore/`                                                                                                   | Scenes, timelines, spring/cubic easing, paths, text, shaders (`native+js`, zero FFI)                                                                                 |
| `MotionCurve/`                                                                                                  | Closed-form spring/timing `Curve` presets (`smooth`, `bouncy`, `soft`, `pop`, `settle`) (`native+js`, zero FFI)                                                      |
| `Motion/`                                                                                                       | Declarative scene builder, state machine, effects, WGSL shader library (`native+js`, zero FFI)                                                                       |
| `MotionSvg/`                                                                                                    | SVG XML parser and scene importer (`native+js`, zero FFI)                                                                                                            |
| `MotionLower/`                                                                                                  | Adaptive Hermite curve fitting, subdivision, and native CA lowering plan (`native+js`, zero FFI)                                                                     |
| `MotionUi/`                                                                                                     | Compositor-first UI transition lowering (`Change`, `Mode::{FromPresentation, Residual}`, `lower_change`, `Backend` trait, `centered_affine`) (`native+js`, zero FFI) |
| `MotionWidget/`                                                                                                 | Stateful playback controller, fit/alignment, Reduce Motion policy (`native+js`, zero FFI)                                                                            |
| `examples/MotionExamples/`, `cmd/MotionCli/`                                                                  | Pure examples and CLI (`native+js`, zero FFI; `MotionBench` lives in `mbt-platforms/benchmarks/MotionBench/`)                                                         |
| `MotionCa/`                                                                                                     | Core Animation & Metal `Stage`, `CABackend` (`@MotionUi.Backend`), frozen-clock parity tests (`native`)                                                              |
| `cmd/MotionVerify/`, `cmd/MotionPreview/`                                                                       | Core Animation `presentation_layer` verifier and preview app (`native`; `MotionCaBench` & `MotionSpike` live in `mbt-platforms/{benchmarks,spikes}/`)                |
| `examples/playground/`                                                                                               | Separate dev-only module `opraying/motion-playground` (never published, workspace member via `--extra-member`): Motion Showcase Studio on `ui-native` hosts — `cmd/Macos` (AppKit live / verify / record) and `cmd/Web` (WAAPI), plus `scripts/{demo,record-motion-qa,verify-web-motion}.sh` |
| `MotionWaapi/`                                                                                                  | Web Animations API (WAAPI) `WaapiBackend` (`@MotionUi.Backend`) over `opraying/js/Animation` (`js`)                                                                  |
| `scripts/`                                                                                                      | `setup-env.sh`, `check-tree.sh`, `motion-build.sh`, `ci.sh`                                                                                                          |
| `BUILD.md`, `README.md`                                                                                         | Build/verification guide and overview. Architecture design                                                                                                           |

## Invariants

- **Zero-FFI root module**: Every package under `opraying/motion` (`MotionCore`, `MotionCurve`, `Motion`, `MotionSvg`, `MotionLower`, `MotionUi`, `MotionWidget`, `examples/MotionExamples`, `cmd/MotionCli`) contains zero `.c`/`.m` files and zero `extern "C"`/`extern "js"` declarations, and must pass `--deny-warn` on both `--target native` and `--target js`.
- **Core Animation spring distortion guard (Spike 1)**: `CASpringAnimation` clamps overdamped (`zeta > 1.0`) springs to critical damping (up to 55% error) and ignores `play_in` time compression. Emit `CASpringAnimation` ONLY when `zeta <= 1.0`, `play_in is None`, and `velocity == 0.0`; all other springs lower through `MotionLower::fit` + `subdivide` into `CAKeyframeAnimation`.
- **Additive residual folding & centered `CATransform3D` (Spike 2)**: `UiAppKit` writes final frames first (`anchorPoint == (0, 0)`) and attaches additive `position`/`bounds.size` residuals (`from - to` -> `0`). More than 2 concurrent additive animations on the same `(node, keyPath)` fold automatically into one `FromPresentation` animation reading `presentation_layer()`. Never mutate `anchorPoint`; compose centered scale/rotation as a `CATransform3D` struct literal on `"transform"`.
- **Live clock vs frozen test clock & display-link pacing (Spike 3)**: Live window animations use `beginTime = 0` (or `layer.convert_time_from_layer(ca_current_media_time()) + delay`). Headless parity tests inject `clock_origin = Some(1000.0)` with `speed = 0` and assert `< 0.01` error against `MotionCurve`. `MotionHost` and the Apple live tools (`MotionPreview`, `MotionVerify` window, visible `MotionCaBench`) use `NSView::on_display_frame`; headless `MotionCaBench` keeps a 60 Hz `NSTimer` for CARenderer capture.
- **Scoped checking under `moon.work`**: Never run unscoped bare `moon check` (which scans `vendor/*` upstream examples) and never modify files under `vendor/*`. Always use `./scripts/motion-build.sh`.

## Forced Recipes

| #   | Situation                                              | Command (from repo root)           | Forbidden substitutes                  |
| --- | ------------------------------------------------------ | ---------------------------------- | -------------------------------------- |
| R1  | Validate tree, imports, FFI isolation & Git index      | `./scripts/check-tree.sh`          | manual grep or skipping index check    |
| R2  | Dual-target `--deny-warn` check & `.mbti` sync         | `./scripts/motion-build.sh check`  | bare `moon check` or per-package loops |
| R3  | Run all unit & frozen-clock CA parity tests            | `./scripts/motion-build.sh test`   | —                                      |
| R4  | Run Core Animation `presentation_layer` scene verifier | `./scripts/motion-build.sh verify` | —                                      |
| R5  | Full CI gate (**once** at end)                         | `./scripts/ci.sh`                  | running partial checks only            |

## Guardrails

- **No upstream mutation**: `vendor/*` repositories are read-only workspace mounts; never edit them from this repo.
- **Case-sensitive Git hygiene**: All MoonBit package directories use `PascalCase` both on disk and in `git ls-files`; never leave lowercase legacy paths in the Git index.
- **Script syntax gate**: After editing any script in `scripts/`, verify `bash -n scripts/*.sh` and run `./scripts/check-tree.sh`.

## Workspace & Temporary Files

- **Shared workspace**: Build/test via `source "$HOME/.cache/mbt/workspaces/core/env.sh"` (one shared `_build/` + `ccache`). Never leave in-repo `_build/`, `.mooncakes/`, or `moon.work` (`mbt-workspace ws hygiene --clean`), and keep registry pins only in `moon.mod`.
- **Temp files (`scratchpad/`)**: Put all agent temp files, logs, screenshots, and probes in `scratchpad/` (gitignored & `.moonignore`d) — never `/tmp`, `$TMPDIR`, or `$HOME`. Never commit or import it.
- **Ephemeral workspaces (exception, must expire)**: A non-core workspace is allowed ONLY for an isolated branch override, a custom member subset absent from core, or parallel-session isolation. It MUST be named with task + date (`$HOME/.cache/mbt/workspaces/<task>-<MMDD>` or `scratchpad/<task>-ws-<MMDD>`) and MUST be deleted at task end. Backstop collector: `mbt-workspace ws gc --clean` (default expiry 48h; `core` and `proofs/` are never collected). Unnamed or undated workspaces are garbage by definition.
- **Task-end cleanup contract (proof-only retention)**: A task is NOT done until cleanup runs. Delete every build workspace/directory you created (cache workspaces, trial `*-ws` dirs, in-repo `_build/`, introduced `node_modules/`/`target/`), then run `mbt-workspace ws hygiene --clean`. Retain ONLY acceptance/handoff proof under `scratchpad/proofs/<MMDD>-<task>/`: screenshots of finished pages, trimmed logs for failures/blockers, and a short report — enough for a human to verify the result and continue the work. Limits per proof dir: at most 20 files and 100 MB total (one representative screenshot per page; tail logs and redact secrets). Everything else left in `scratchpad/` becomes garbage. The final reply MUST carry a cleanup line — `Cleanup: deleted <dirs>; proofs retained at <path> (<n> files, <size>)` — no cleanup line means the task is incomplete.
- **Recovery**: Missing/moved repo → re-run `mbt-workspace ws init ...`; isolated branch build → `mbt-workspace ws init --workspace-dir "$HOME/.cache/mbt/workspaces/<branch>" --override <mod>=<dir>`.

## Development & Release Workflow

- **Daily loop**: Load workspace env → edit across repos → run checks/tests → sync `pkg.generated.mbti` (`moon info`) → commit with Conventional Commits (`feat:`, `fix:`, `feat!:`/`BREAKING CHANGE:` for public API changes, `docs:`/`test:`/`chore:` for non-release changes).
- **No manual versioning**: Never bump `moon.mod` `version`, tag `v*`, or run `moon publish` manually; keep `.moonignore` / `.mbtx` prebuilds clean (`mbt-workspace ci package-audit`).
- **Milestones**: Versioning, `CHANGELOG.md`, `moon work sync` pins, `MOON_WORK=off` gating, consumer acceptance, and publishing are automated in `mbt-workspace` (`milestone plan` → `run` → `remote`; see `mbt-workspace/RELEASE_FLOW.md`).