#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=setup-env.sh
source "${REPO_ROOT}/scripts/setup-env.sh"
cd "${REPO_ROOT}"

ROOT_PKGS=(
  MotionCore
  MotionCurve
  Motion
  MotionSvg
  MotionLower
  MotionUi
  MotionWidget
  examples/MotionExamples
  cmd/MotionCli
  bench/MotionBench
)

APPLE_PKGS=(
  apple/MotionCa
  apple/cmd/MotionVerify
  apple/cmd/MotionPreview
  apple/bench/MotionCaBench
  apple/spike/MotionSpike
)

HOST_PKGS=(
  hosts/ui-native/MotionUiNative
  hosts/ui-native/MotionUiSampler
  hosts/ui-native/examples/MotionUiDemo
)

WEB_PKGS=(
  web/MotionWaapi
  hosts/ui-native/MotionUiSampler
  hosts/ui-native/MotionUiDom
  hosts/ui-native/examples/MotionWebDemo
)

NATIVE_PKGS=("${ROOT_PKGS[@]}" "${APPLE_PKGS[@]}" "${HOST_PKGS[@]}")
JS_PKGS=("${ROOT_PKGS[@]}" "${WEB_PKGS[@]}")

usage() {
  cat <<'EOF'
Usage: scripts/motion-build.sh <command> [args...]

Commands:
  check    Single-process moon check --deny-warn (native + js) and moon info sync
  test     Run unit tests on opraying/motion (native + js), apple/MotionCa, and hosts/ui-native
  verify   Run Core Animation presentation_layer parity verifier (apple/cmd/MotionVerify --verify)
  uidemo   Run MotionUiDemo (pass args after optional --, e.g. uidemo -- --verify-motion)
EOF
}

cmd="${1:-}"
shift || true

case "${cmd}" in
  check)
    echo "[motion-build] Checking native workspace packages (--deny-warn)..."
    MBT_TARGET=macos moon check --target native --deny-warn "${NATIVE_PKGS[@]}"
    echo "[motion-build] Checking js root & web packages (--deny-warn)..."
    MBT_TARGET=js moon check --target js --deny-warn "${JS_PKGS[@]}"
    echo "[motion-build] Syncing pkg.generated.mbti via moon info..."
    MBT_TARGET=macos moon info --target native "${NATIVE_PKGS[@]}"
    MBT_TARGET=js moon info --target js "${WEB_PKGS[@]}"
    echo "[motion-build] check PASS."
    ;;
  test)
    echo "[motion-build] Running native unit & CA parity tests..."
    MBT_TARGET=macos moon test --target native \
      MotionCore MotionCurve Motion MotionSvg MotionLower MotionUi MotionWidget examples/MotionExamples \
      apple/MotionCa apple/cmd/MotionPreview \
      hosts/ui-native/MotionUiNative hosts/ui-native/MotionUiSampler
    echo "[motion-build] Running js unit tests (root module + web/MotionWaapi + MotionUiSampler + MotionUiDom)..."
    MBT_TARGET=js moon test --target js \
      MotionCore MotionCurve Motion MotionSvg MotionLower MotionUi MotionWidget examples/MotionExamples \
      web/MotionWaapi hosts/ui-native/MotionUiSampler hosts/ui-native/MotionUiDom
    echo "[motion-build] test PASS."
    ;;
  verify)
    echo "[motion-build] Running Core Animation presentation_layer verifier (--release)..."
    MBT_TARGET=macos moon run --release --target native apple/cmd/MotionVerify -- --verify "$@"
    ;;
  uidemo)
    if [[ "${1:-}" == "--" ]]; then
      shift
    fi
    echo "[motion-build] Running MotionUiDemo (--release) $*"
    MBT_TARGET=macos moon run --release --target native hosts/ui-native/examples/MotionUiDemo -- "$@"
    ;;
  *)
    usage
    exit 2
    ;;
esac
