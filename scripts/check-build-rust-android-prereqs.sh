#!/usr/bin/env bash
# Checks the call order of scripts/build-rust-android.sh with stand-ins for cargo and rustup (#173):
#   - without cargo-ndk it exits 1 with the install command and never calls rustup;
#   - with cargo-ndk it adds both Rust targets for the repository toolchain, resolves
#     that toolchain's cargo, and builds arm64-v8a and x86_64.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT
mkdir "$scratch_dir/bin"
log="$scratch_dir/calls.log"

cat > "$scratch_dir/bin/cargo" <<'STUB'
#!/bin/sh
echo "cargo $*" >> "$STUB_LOG"
if [ "$1" = "ndk" ] && [ "$2" = "--version" ] && [ "${STUB_HAS_NDK:-}" != 1 ]; then
  exit 101
fi
exit 0
STUB
cat > "$scratch_dir/bin/rustup" <<'STUB'
#!/bin/sh
echo "rustup $*" >> "$STUB_LOG"
exit 0
STUB
chmod +x "$scratch_dir/bin/cargo" "$scratch_dir/bin/rustup"

run_build() {
  : > "$log"
  STUB_LOG="$log" STUB_HAS_NDK="$1" PATH="$scratch_dir/bin:/usr/bin:/bin" \
    bash scripts/build-rust-android.sh 2> "$scratch_dir/stderr" > /dev/null
}

fail() {
  echo "FAIL: $1" >&2
  echo "--- calls ---" >&2
  cat "$log" >&2
  echo "--- stderr ---" >&2
  cat "$scratch_dir/stderr" >&2
  exit 1
}

# Without cargo-ndk: exit 1, the install command, and no rustup call.
status=0
run_build 0 || status=$?
[ "$status" -eq 1 ] || fail "expected exit status 1 without cargo-ndk, got $status"
grep -qF 'cargo install cargo-ndk --version 4.1.2 --locked' "$scratch_dir/stderr" ||
  fail "the install command is missing from the message"
! grep -q '^rustup ' "$log" || fail "rustup was called before the cargo-ndk check"
[ "$(cat "$log")" = "cargo ndk --version" ] || fail "expected only 'cargo ndk --version' to be called"

# With cargo-ndk: check first, then both targets, then both ABIs.
run_build 1 || fail "expected exit status 0 with cargo-ndk"
toolchain="$(sed -n -E "s/^[[:space:]]*channel[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" rust-toolchain.toml)"
[ -n "$toolchain" ] || fail "could not read the toolchain channel from rust-toolchain.toml"
expected="cargo ndk --version
rustup target add --toolchain $toolchain aarch64-linux-android x86_64-linux-android
rustup which --toolchain $toolchain cargo
cargo ndk -t arm64-v8a -t x86_64 -o apps/android/app/src/main/jniLibs build --locked -p authenticator-bridge --release"
[ "$(cat "$log")" = "$expected" ] || fail "unexpected calls with cargo-ndk"

echo "build-rust-android.sh checks cargo-ndk before adding targets: OK"
