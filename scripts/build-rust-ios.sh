#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

ios_device="aarch64-apple-ios"
ios_simulator="aarch64-apple-ios-sim"

# Use the checkout's rustup-selected toolchain for cargo and rustc, even when
# a standalone cargo comes first on PATH.
toolchain_bin="$(dirname "$(rustup which cargo)")"
export PATH="$toolchain_bin:$PATH"

rustup target add "$ios_device" "$ios_simulator"
cargo build --locked -p authenticator-bridge --release --target "$ios_device"
cargo build --locked -p authenticator-bridge --release --target "$ios_simulator"

output="$repo_root/build/ios/AuthenticatorCore.xcframework"

target_dir="$(cargo metadata --format-version=1 --no-deps |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["target_directory"])')"

rm -rf "$output"

xcodebuild -create-xcframework \
  -library "$target_dir/$ios_device/release/libauthenticator_bridge.a" \
  -headers apps/ios/Authenticator/Generated \
  -library "$target_dir/$ios_simulator/release/libauthenticator_bridge.a" \
  -headers apps/ios/Authenticator/Generated \
  -output "$output"
