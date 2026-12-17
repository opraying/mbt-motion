#!/usr/bin/env bash
# Build and launch the Motion Showcase Studio.
#
#   scripts/demo.sh [native-mode]     # AppKit, default --live (see cmd/Macos usage)
#   scripts/demo.sh web [--port PORT] # WAAPI bundle served locally
set -euo pipefail
PLAYGROUND_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${PLAYGROUND_DIR}/../.." && pwd)"
# shellcheck source=/dev/null
source "${MBT_WORKSPACE_ENV:-${HOME}/.cache/mbt/workspaces/core/env.sh}"
cd "${PLAYGROUND_DIR}"
BUILD_ROOT="${HOLT_MOON_TARGET:?HOLT_MOON_TARGET unset: source the workspace env.sh}"

if [[ "${1:-}" == "web" ]]; then
  shift
  port="18766"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --port)
        port="${2:?missing value for --port}"
        shift 2
        ;;
      *)
        echo "ERROR: unknown argument: $1" >&2
        exit 1
        ;;
    esac
  done
  echo "==> building cmd/Web (js --release)"
  MBT_TARGET=js moon build --target js --release cmd/Web
  out_dir="${REPO_ROOT}/scratchpad/motion-web-demo"
  mkdir -p "${out_dir}"
  cp "${BUILD_ROOT}/js/release/build/opraying/motion-playground/cmd/Web/Web.js" "${out_dir}/motion-web-demo.js"
  cp "${PLAYGROUND_DIR}/cmd/Web/index.html" "${out_dir}/index.html"
  echo "==> serving http://127.0.0.1:${port}/"
  exec python3 -m http.server "${port}" --bind 127.0.0.1 --directory "${out_dir}"
fi

mode="${1:---live}"
echo "==> building cmd/Macos (MBT_TARGET=macos)"
MBT_TARGET=macos moon build --target native cmd/Macos
exec "${BUILD_ROOT}/native/debug/build/opraying/motion-playground/cmd/Macos/Macos.exe" "${mode}"
