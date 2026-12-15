#!/usr/bin/env bash
# Regression test: build-rust-ios.sh must use the checkout's rustup toolchain
# for target installation and cargo, in either PATH order, and must package
# both iOS device and simulator slices. Uses fake rustup/cargo/xcodebuild
# binaries in a scratch directory.
set -euo pipefail

src_script="$(cd "$(dirname "$0")" && pwd)/build-rust-ios.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

repo="$work/repo"
standalone_bin="$work/standalone-bin"
rustup_bin="$work/rustup-bin"
toolchain_bin="$work/toolchain/bin"
mkdir -p "$repo/scripts" "$standalone_bin" "$rustup_bin" "$toolchain_bin"
cp "$src_script" "$repo/scripts/build-rust-ios.sh"

export LOG="$work/calls.log"
export FAKE_TARGET_DIR="$work/cargo-target"
export FAKE_TOOLCHAIN_CARGO="$toolchain_bin/cargo"
: > "$LOG"

# Homebrew-style standalone cargo: does not have the iOS targets installed.
cat > "$standalone_bin/cargo" <<'EOF'
#!/usr/bin/env bash
echo "standalone-cargo $*" >> "$LOG"
echo "error[E0463]: can't find crate for 'core'" >&2
echo "  = note: the 'aarch64-apple-ios' target may not be installed" >&2
exit 101
EOF

# rustup: reports the checkout's toolchain cargo and accepts target add.
cat > "$rustup_bin/rustup" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "target add "*) echo "rustup $*" >> "$LOG" ;;
  "which cargo")
    if [ -n "${FAKE_RUSTUP_WHICH_FAIL:-}" ]; then exit 1; fi
    echo "$FAKE_TOOLCHAIN_CARGO" ;;
  *) echo "fake rustup: unsupported: $*" >&2; exit 1 ;;
esac
EOF

# xcodebuild: record the call, then create the framework at -output with one
# entry per -library slice that exists on disk.
cat > "$rustup_bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
echo "xcodebuild $*" >> "$LOG"
output=""
libs=()
while [ $# -gt 0 ]; do
  case "$1" in
    -library) libs+=("$2"); shift 2 ;;
    -output) output="$2"; shift 2 ;;
    *) shift ;;
  esac
done
[ -n "$output" ] || { echo "fake xcodebuild: missing -output" >&2; exit 1; }
mkdir -p "$output"
: > "$output/slices.txt"
for lib in "${libs[@]}"; do
  [ -f "$lib" ] || { echo "fake xcodebuild: missing slice $lib" >&2; exit 1; }
  echo "$lib" >> "$output/slices.txt"
done
EOF

# Toolchain cargo: the one that has the iOS targets. A build writes the static
# library for its --target so xcodebuild can package it.
cat > "$toolchain_bin/cargo" <<'EOF'
#!/usr/bin/env bash
echo "toolchain-cargo $*" >> "$LOG"
case "$1" in
  metadata) printf '{"target_directory":"%s"}\n' "$FAKE_TARGET_DIR" ;;
  build)
    target=""
    prev=""
    for arg in "$@"; do
      if [ "$prev" = "--target" ]; then target="$arg"; fi
      prev="$arg"
    done
    mkdir -p "$FAKE_TARGET_DIR/$target/release"
    : > "$FAKE_TARGET_DIR/$target/release/libauthenticator_bridge.a" ;;
  *) exit 1 ;;
esac
EOF

chmod +x "$standalone_bin/cargo" "$rustup_bin/rustup" "$rustup_bin/xcodebuild" "$toolchain_bin/cargo"

fail() {
  echo "$1"
  echo "--- calls ---"
  cat "$LOG"
  echo "FAIL: $2"
  exit 1
}

# Order 1: standalone cargo first on PATH. Order 2: rustup bin first, with the
# standalone cargo after it. The script must pick the toolchain cargo in both.
for order in standalone-first standalone-last; do
  case "$order" in
    standalone-first) search_path="$standalone_bin:$rustup_bin:$PATH" ;;
    standalone-last) search_path="$rustup_bin:$standalone_bin:$PATH" ;;
  esac

  rm -rf "$repo/build"
  : > "$LOG"
  set +e
  output="$(env PATH="$search_path" bash "$repo/scripts/build-rust-ios.sh" 2>&1)"
  status=$?
  set -e

  [ "$status" -eq 0 ] || fail "$output" "[$order] build-rust-ios.sh exited $status"

  grep -q "^standalone-cargo" "$LOG" && fail "$output" "[$order] standalone cargo was invoked"

  for target in aarch64-apple-ios aarch64-apple-ios-sim; do
    grep -qx "toolchain-cargo build --locked -p authenticator-bridge --release --target $target" "$LOG" \
      || fail "$output" "[$order] cargo build for $target did not use the toolchain cargo"
    grep -q "^rustup target add .*$target" "$LOG" \
      || fail "$output" "[$order] rustup did not add the $target target"
  done

  grep -q "^xcodebuild -create-xcframework" "$LOG" || fail "$output" "[$order] xcodebuild was not run"

  # Both device and simulator slices must be packaged, and the framework must
  # be published at the path Xcode links.
  framework="$repo/build/ios/AuthenticatorCore.xcframework"
  [ -d "$framework" ] || fail "$output" "[$order] xcframework was not published"
  for target in aarch64-apple-ios aarch64-apple-ios-sim; do
    slice="$FAKE_TARGET_DIR/$target/release/libauthenticator_bridge.a"
    grep -qxF "$slice" "$framework/slices.txt" \
      || fail "$output" "[$order] xcframework is missing the $target slice"
  done
done

# A failed rustup lookup must stop the build before PATH is changed or any
# target, cargo or xcodebuild step runs.
rm -rf "$repo/build"
: > "$LOG"
set +e
output="$(env PATH="$standalone_bin:$rustup_bin:$PATH" FAKE_RUSTUP_WHICH_FAIL=1 bash "$repo/scripts/build-rust-ios.sh" 2>&1)"
status=$?
set -e
[ "$status" -ne 0 ] || fail "$output" "build-rust-ios.sh continued after failed rustup lookup"
[ ! -s "$LOG" ] || fail "$output" "build ran commands after failed rustup lookup"
grep -q "could not locate cargo" <<<"$output" || fail "$output" "failed lookup did not report a clear error"

echo "PASS: iOS build uses the rustup toolchain cargo in both PATH orders and packages device and simulator slices"
