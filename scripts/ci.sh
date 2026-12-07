#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

echo "=== [CI 1/5] check-tree ==="
./scripts/check-tree.sh

echo "=== [CI 2/5] motion-build check ==="
./scripts/motion-build.sh check

echo "=== [CI 3/5] motion-build test ==="
./scripts/motion-build.sh test

echo "=== [CI 4/5] motion-build verify ==="
./scripts/motion-build.sh verify

echo "=== [CI 5/5] MotionUiDemo --verify-motion, --verify-showcase & --verify-notebook ==="
./scripts/motion-build.sh uidemo -- --verify-motion
./scripts/motion-build.sh uidemo -- --verify-showcase
./scripts/motion-build.sh uidemo -- --verify-notebook

echo "=== [CI] ALL 5 GATES PASSED ==="
