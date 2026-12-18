#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

# Run Cargo and rustc from the toolchain this checkout selects. rustup installs the iOS targets into
# that toolchain, so a different Cargo earlier on PATH, such as Homebrew's standalone one, would
# build without them and fail to find the standard library.
toolchain_bin="$(dirname "$(rustup which cargo)")"
export PATH="$toolchain_bin:$PATH"

ios_device="aarch64-apple-ios"
ios_simulator="aarch64-apple-ios-sim"

# Use the checkout's rustup-selected toolchain for cargo and rustc, even when
# a standalone cargo comes first on PATH.
cargo_path="$(rustup which cargo)" || {
  echo "error: rustup could not locate cargo for the selected toolchain" >&2
  exit 1
}
if [ -z "$cargo_path" ]; then
  echo "error: rustup could not locate cargo for the selected toolchain" >&2
  exit 1
fi
toolchain_bin="$(dirname "$cargo_path")"
export PATH="$toolchain_bin:$PATH"

rustup target add "$ios_device" "$ios_simulator"
cargo build --locked -p authenticator-bridge --release --target "$ios_device"
cargo build --locked -p authenticator-bridge --release --target "$ios_simulator"

output="$repo_root/build/ios/AuthenticatorCore.xcframework"

target_dir="$(cargo metadata --format-version=1 --no-deps |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["target_directory"])')"

# Package into a scratch folder next to the published path, and replace the previous framework
# only once packaging succeeds: a failed rebuild keeps the framework Xcode links, and a failure
# on a fresh checkout leaves nothing at the published path.
mkdir -p "$(dirname "$output")"
staging="$(mktemp -d "$(dirname "$output")/.AuthenticatorCore.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

xcodebuild -create-xcframework \
  -library "$target_dir/$ios_device/release/libauthenticator_bridge.a" \
  -headers apps/ios/Authenticator/Generated \
  -library "$target_dir/$ios_simulator/release/libauthenticator_bridge.a" \
  -headers apps/ios/Authenticator/Generated \
  -output "$staging/AuthenticatorCore.xcframework"

rm -rf "$output"
mv "$staging/AuthenticatorCore.xcframework" "$output"
