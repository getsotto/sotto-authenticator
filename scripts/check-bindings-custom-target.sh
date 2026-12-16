#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT
target_dir="$scratch_dir/cargo target"

CARGO_TARGET_DIR="$target_dir" ./scripts/smoke-swift-bridge.sh
smoke_binary="$target_dir/swift-bridge-smoke"
if [[ ! -f "$smoke_binary" || ! -x "$smoke_binary" ]]; then
  printf 'Error: expected executable Swift bridge smoke binary at %s\n' "$smoke_binary" >&2
  exit 1
fi
git diff --exit-code -- apps/ios/Authenticator/Generated \
  apps/android/app/src/main/java/dev/getsotto/authenticator/authenticator_bridge.kt
