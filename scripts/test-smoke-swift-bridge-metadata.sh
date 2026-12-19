#!/usr/bin/env bash
# Checks how scripts/smoke-swift-bridge.sh reports a failed target directory lookup, with stand-ins
# for cargo, the binding generator and swiftc. It runs a copy of the script in a scratch tree.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT
tree="$scratch_dir/tree"
mkdir -p "$scratch_dir/bin" "$tree/scripts"
cp "$repo_root/scripts/smoke-swift-bridge.sh" "$tree/scripts/"

generator_calls="$scratch_dir/generator-calls"
# The real generator builds the bridge library, which creates the Cargo target directory.
cat > "$tree/scripts/generate-bindings.sh" <<'STUB'
#!/usr/bin/env bash
echo called >> "$GENERATOR_CALLS"
mkdir -p "$STUB_TARGET_DIR"
STUB
chmod +x "$tree/scripts/generate-bindings.sh"

cat > "$scratch_dir/bin/cargo" <<'STUB'
#!/usr/bin/env bash
if [[ "$STUB_CARGO_MODE" == fail ]]; then
  echo "error: could not load Cargo configuration" >&2
  exit "${STUB_CARGO_STATUS:-101}"
fi
printf '{"target_directory": "%s"}\n' "$STUB_TARGET_DIR"
STUB
# Writes a smoke binary at the path given to -o, as the real compiler would.
cat > "$scratch_dir/bin/swiftc" <<'STUB'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
  if [[ "$1" == -o ]]; then out="$2"; fi
  shift
done
printf '#!/usr/bin/env bash\necho smoke binary ran\n' > "$out"
chmod +x "$out"
STUB
chmod +x "$scratch_dir/bin/cargo" "$scratch_dir/bin/swiftc"

stdout_file="$scratch_dir/stdout"
stderr_file="$scratch_dir/stderr"
status=0

run_smoke() {
  : > "$generator_calls"
  if GENERATOR_CALLS="$generator_calls" STUB_CARGO_MODE="$1" STUB_CARGO_STATUS="${STUB_CARGO_STATUS:-101}" \
    STUB_TARGET_DIR="$scratch_dir/cargo target" \
    PATH="$scratch_dir/bin:$PATH" bash "$tree/scripts/smoke-swift-bridge.sh" >"$stdout_file" 2>"$stderr_file"; then
    status=0
  else
    status=$?
  fi
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  cat "$stderr_file" >&2
  exit 1
}

run_smoke fail
[[ "$status" -eq 101 ]] || fail "a failed cargo metadata exited $status, expected Cargo's status 101"
grep -Fq 'error: could not load Cargo configuration' "$stderr_file" || fail "Cargo's diagnostic was not shown"
! grep -Fq 'Traceback' "$stderr_file" || fail "a Python traceback was printed"
[[ ! -s "$generator_calls" ]] || fail "the binding generator ran after the lookup failed"
printf 'PASS: a failed lookup shows Cargo'"'"'s diagnostic and exit status without a traceback\n'

# Check another exit code so a hard-coded 101 cannot pass as status propagation.
STUB_CARGO_STATUS=42 run_smoke fail
[[ "$status" -eq 42 ]] || fail "expected Cargo's status 42, got $status"

run_smoke ok
[[ "$status" -eq 0 ]] || fail "a successful lookup exited $status"
grep -Fq 'smoke binary ran' "$stdout_file" || fail "the smoke binary in the spaced target directory did not run"
[[ -s "$generator_calls" ]] || fail "the binding generator did not run"
printf 'PASS: a target directory containing a space still builds and runs the smoke binary\n'
