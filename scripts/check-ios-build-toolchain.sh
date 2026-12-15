#!/usr/bin/env bash
# Regression test: build-rust-ios.sh must use the checkout's rustup toolchain
# for target installation and cargo, even when a standalone cargo comes first
# on PATH. Uses fake rustup/cargo/xcodebuild binaries in a scratch directory.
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

# xcodebuild: record the call only.
cat > "$rustup_bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
echo "xcodebuild $*" >> "$LOG"
EOF

# Toolchain cargo: the one that has the iOS targets.
cat > "$toolchain_bin/cargo" <<'EOF'
#!/usr/bin/env bash
echo "toolchain-cargo $*" >> "$LOG"
case "$1" in
  metadata) printf '{"target_directory":"%s"}\n' "$FAKE_TARGET_DIR" ;;
  build) ;;
  *) exit 1 ;;
esac
EOF

chmod +x "$standalone_bin/cargo" "$rustup_bin/rustup" "$rustup_bin/xcodebuild" "$toolchain_bin/cargo"

set +e
output="$(env PATH="$standalone_bin:$rustup_bin:$PATH" bash "$repo/scripts/build-rust-ios.sh" 2>&1)"
status=$?
set -e

fail() {
  echo "$output"
  echo "--- calls ---"
  cat "$LOG"
  echo "FAIL: $1"
  exit 1
}

[ "$status" -eq 0 ] || fail "build-rust-ios.sh exited $status"

for target in aarch64-apple-ios aarch64-apple-ios-sim; do
  grep -qx "toolchain-cargo build --locked -p authenticator-bridge --release --target $target" "$LOG" \
    || fail "cargo build for $target did not use the toolchain cargo"
done

grep -q "^xcodebuild -create-xcframework" "$LOG" || fail "xcodebuild was not run"
# A failed rustup lookup must stop the build before PATH is changed or any
# target, cargo or xcodebuild step runs.
: > "$LOG"
set +e
output="$(env PATH="$standalone_bin:$rustup_bin:$PATH" FAKE_RUSTUP_WHICH_FAIL=1 bash "$repo/scripts/build-rust-ios.sh" 2>&1)"
status=$?
set -e
[ "$status" -ne 0 ] || fail "build-rust-ios.sh continued after failed rustup lookup"
[ ! -s "$LOG" ] || fail "build ran commands after failed rustup lookup"
grep -q "could not locate cargo" <<<"$output" || fail "failed lookup did not report a clear error"

echo "PASS: iOS build uses the rustup toolchain cargo with standalone cargo first on PATH"
