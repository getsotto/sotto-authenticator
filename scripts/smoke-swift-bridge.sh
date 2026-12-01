#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

cargo build -p authenticator-bridge --lib
./scripts/generate-bindings.sh
# Determine the target directory
TARGET_DIR="${CARGO_TARGET_DIR:-target}"

swiftc \
  -Xcc -fmodule-map-file=apps/ios/Authenticator/Generated/authenticator_bridgeFFI.modulemap \
  -I apps/ios/Authenticator/Generated \
  -L "$TARGET_DIR/debug" -lauthenticator_bridge \
  apps/ios/Authenticator/Generated/authenticator_bridge.swift \
  scripts/SwiftBridgeSmoke.swift \
  -o "$TARGET_DIR/swift-bridge-smoke"
DYLD_LIBRARY_PATH="$repo_root/$TARGET_DIR/debug${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}" \
  "$TARGET_DIR/swift-bridge-smoke"
