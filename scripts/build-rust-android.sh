#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

toolchain="$(sed -n -E "s/^[[:space:]]*channel[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" rust-toolchain.toml)"
[ -n "$toolchain" ] || {
  echo "could not read the toolchain channel from rust-toolchain.toml" >&2
  exit 1
}

rustup target add --toolchain "$toolchain" aarch64-linux-android x86_64-linux-android

# Run cargo ndk with the repository toolchain's cargo, not whichever cargo
# comes first on PATH (for example a standalone Homebrew install).
toolchain_cargo="$(rustup which --toolchain "$toolchain" cargo)"
export PATH="$(dirname "$toolchain_cargo"):$PATH"
export RUSTUP_TOOLCHAIN="$toolchain"

# Check for cargo-ndk before rustup downloads two targets the build could not use.
if ! cargo ndk --version >/dev/null 2>&1; then
  echo "cargo-ndk is not installed. Install the version CI uses:" >&2
  echo "  cargo install cargo-ndk --version 4.1.2 --locked" >&2
  exit 1
fi

rustup target add --toolchain "$toolchain" aarch64-linux-android x86_64-linux-android
cargo ndk -t arm64-v8a -t x86_64 -o apps/android/app/src/main/jniLibs \
  build --locked -p authenticator-bridge --release
