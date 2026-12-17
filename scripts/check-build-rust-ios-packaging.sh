#!/usr/bin/env bash
# Checks how scripts/build-rust-ios.sh handles a failing xcodebuild, with stand-ins for the build
# tools (#170). It runs a copy of the script in a scratch tree, so build/ios in the repo is untouched.
# Another Cargo comes first on PATH, as Homebrew's standalone Cargo can (#286).
#   - a failed packaging step exits non-zero and keeps the previous framework and its contents;
#   - on a fresh tree a failed packaging step leaves nothing at the published path;
#   - a successful retry replaces the old framework with one that has both slices.
#   - the selected toolchain's Cargo does every build and lookup, whichever Cargo comes first on PATH.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"

scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT
tree="$scratch_dir/tree"
mkdir -p "$scratch_dir/bin" "$scratch_dir/toolchain/bin" "$scratch_dir/other/bin" "$tree/scripts"
cp "$repo_root/scripts/build-rust-ios.sh" "$tree/scripts/"
output="$tree/build/ios/AuthenticatorCore.xcframework"

# rustup reports the selected toolchain's Cargo, as "rustup which cargo" does.
cat > "$scratch_dir/bin/rustup" <<'STUB'
#!/bin/sh
if [ "$1" = "which" ]; then
  echo "$STUB_TOOLCHAIN_BIN/$2"
fi
exit 0
STUB
cat > "$scratch_dir/toolchain/bin/cargo" <<'STUB'
#!/bin/sh
echo "$*" >> "$STUB_SELECTED_CARGO_CALLS"
if [ "$1" = "metadata" ]; then
  printf '{"target_directory": "%s"}\n' "$STUB_TARGET_DIR"
fi
exit 0
STUB
# A Cargo that lacks the iOS targets, which must never run.
cat > "$scratch_dir/other/bin/cargo" <<'STUB'
#!/bin/sh
echo "$*" >> "$STUB_OTHER_CARGO_CALLS"
echo "error[E0463]: can't find crate for `core`" >&2
exit 99
STUB
cat > "$scratch_dir/bin/xcodebuild" <<'STUB'
#!/bin/sh
if [ "${STUB_XCODEBUILD_FAILS:-}" = 1 ]; then
  echo "xcodebuild: stub failure" >&2
  exit 42
fi
# Create the framework named by -output, with one marker file per -library given.
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    -output) out="$2"; shift ;;
    -library) libs="${libs:-} $2"; shift ;;
  esac
  shift
done
mkdir -p "$out"
for lib in $libs; do
  slice="$(basename "$(dirname "$(dirname "$lib")")")"
  echo "new build" > "$out/$slice"
done
STUB
chmod +x "$scratch_dir/bin/rustup" "$scratch_dir/toolchain/bin/cargo" "$scratch_dir/other/bin/cargo" \
  "$scratch_dir/bin/xcodebuild"
selected_calls="$scratch_dir/selected-cargo-calls"
other_calls="$scratch_dir/other-cargo-calls"

# The second argument is a PATH prefix that puts another Cargo first, or empty for none.
run_build() {
  : > "$selected_calls"
  : > "$other_calls"
  STUB_TARGET_DIR="$scratch_dir/target" STUB_XCODEBUILD_FAILS="$1" \
    STUB_TOOLCHAIN_BIN="$scratch_dir/toolchain/bin" \
    STUB_SELECTED_CARGO_CALLS="$selected_calls" STUB_OTHER_CARGO_CALLS="$other_calls" \
    PATH="${2:+$2:}$scratch_dir/bin:$PATH" \
    bash "$tree/scripts/build-rust-ios.sh" > /dev/null 2> "$scratch_dir/stderr"
}

fail() {
  echo "FAIL: $1" >&2
  cat "$scratch_dir/stderr" >&2
  exit 1
}

leftovers() { find "$tree/build/ios" -mindepth 1 -maxdepth 1 ! -name AuthenticatorCore.xcframework 2>/dev/null || true; }

# Fresh tree, failing packager: non-zero status, nothing at the published path, no scratch folder left.
status=0
run_build 1 || status=$?
[ "$status" -eq 42 ] || fail "expected exit status 42 from the failing packager, got $status"
[ ! -e "$output" ] || fail "a failed first build left something at the published path"
[ -z "$(leftovers)" ] || fail "a failed build left a staging folder behind"

# Previous framework present, failing packager: it survives with its contents.
mkdir -p "$output"
echo "previous build" > "$output/marker"
status=0
run_build 1 || status=$?
[ "$status" -eq 42 ] || fail "expected exit status 42 from the failing packager, got $status"
[ "$(cat "$output/marker")" = "previous build" ] || fail "the previous framework was not preserved"
[ -z "$(leftovers)" ] || fail "a failed build left a staging folder behind"

# Successful retry: the old framework is replaced by one with both slices.
run_build 0 || fail "expected the retry to succeed"
[ ! -e "$output/marker" ] || fail "the previous framework was not replaced"
[ "$(cat "$output/aarch64-apple-ios")" = "new build" ] || fail "the device slice is missing"
[ "$(cat "$output/aarch64-apple-ios-sim")" = "new build" ] || fail "the simulator slice is missing"
[ -z "$(leftovers)" ] || fail "a successful build left a staging folder behind"

# Either order of Cargo on PATH: the selected toolchain's Cargo does both builds and the lookup.
assert_selected_cargo_ran() {
  grep -q '^build .*--target aarch64-apple-ios$' "$selected_calls" || fail "$1: the device build did not use the selected Cargo"
  grep -q '^build .*--target aarch64-apple-ios-sim$' "$selected_calls" || fail "$1: the simulator build did not use the selected Cargo"
  grep -q '^metadata' "$selected_calls" || fail "$1: the target directory lookup did not use the selected Cargo"
}

run_build 0 || fail "expected the build to succeed with only the selected Cargo on PATH"
assert_selected_cargo_ran "selected Cargo only"

run_build 0 "$scratch_dir/other/bin" || fail "expected the build to succeed with another Cargo first on PATH"
assert_selected_cargo_ran "another Cargo first"
[ ! -s "$other_calls" ] || fail "the Cargo that comes first on PATH was used"

echo "build-rust-ios.sh keeps the previous framework when packaging fails: OK"
