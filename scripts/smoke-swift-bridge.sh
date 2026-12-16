#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

# Read the metadata before parsing it, so a Cargo failure stops the script with Cargo's own
# diagnostic and exit status instead of handing Python an empty input.
cargo_metadata="$(cargo metadata --format-version=1 --no-deps)"
target_dir="$(python3 -c 'import json, sys; print(json.load(sys.stdin)["target_directory"])' <<< "$cargo_metadata")"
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
