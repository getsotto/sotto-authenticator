#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT
target_dir="$scratch_dir/cargo target"

CARGO_TARGET_DIR="$target_dir" ./scripts/smoke-swift-bridge.sh
test -x "$target_dir/swift-bridge-smoke"
git diff --exit-code -- apps/ios/Authenticator/Generated \
  apps/android/app/src/main/java/dev/getsotto/authenticator/authenticator_bridge.kt
