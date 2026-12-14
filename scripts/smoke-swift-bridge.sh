#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

metadata_file="$(mktemp)"
trap 'rm -f "$metadata_file"' EXIT
cargo metadata --format-version=1 --no-deps >"$metadata_file"
target_dir="$(python3 -c 'import json, sys; print(json.load(sys.stdin)["target_directory"])' <"$metadata_file")"
library_dir="$target_dir/debug"
smoke_binary="$target_dir/swift-bridge-smoke"

./scripts/generate-bindings.sh
swiftc \
  -Xcc -fmodule-map-file=apps/ios/Authenticator/Generated/authenticator_bridgeFFI.modulemap \
  -I apps/ios/Authenticator/Generated \
  -L "$library_dir" -lauthenticator_bridge \
  apps/ios/Authenticator/Generated/authenticator_bridge.swift \
  scripts/SwiftBridgeSmoke.swift \
  -o "$smoke_binary"
DYLD_LIBRARY_PATH="$library_dir${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}" \
  "$smoke_binary"
