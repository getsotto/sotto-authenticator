#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT

mkdir -p "$scratch_dir/scripts"
cp "$repo_root/scripts/check-bindings-custom-target.sh" \
  "$scratch_dir/scripts/check-bindings-custom-target.sh"
git -C "$scratch_dir" init -q

smoke_script="$scratch_dir/scripts/smoke-swift-bridge.sh"
cat > "$smoke_script" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$CARGO_TARGET_DIR"
smoke_binary="$CARGO_TARGET_DIR/swift-bridge-smoke"
case "$SMOKE_MODE" in
  missing)
    ;;
  non-executable)
    printf 'fixture\n' > "$smoke_binary"
    chmod 644 "$smoke_binary"
    ;;
  executable)
    printf '#!/usr/bin/env bash\nexit 0\n' > "$smoke_binary"
    chmod 755 "$smoke_binary"
    ;;
  *)
    printf 'unexpected smoke mode: %s\n' "$SMOKE_MODE" >&2
    exit 1
    ;;
esac
printf 'helper: success\n'
SH
chmod +x "$smoke_script"

output="$scratch_dir/output"
error="$scratch_dir/error"
case_status=0

run_case() {
  local mode="$1"
  if SMOKE_MODE="$mode" \
    "$scratch_dir/scripts/check-bindings-custom-target.sh" >"$output" 2>"$error"; then
    case_status=0
  else
    case_status=$?
  fi
}

assert_failure() {
  local mode="$1"
  run_case "$mode"
  if [[ "$case_status" -ne 1 ]]; then
    printf 'FAIL: %s case exited %s, expected 1\n' "$mode" "$case_status" >&2
    exit 1
  fi
  if ! grep -Fq 'expected executable Swift bridge smoke binary at ' "$error"; then
    printf 'FAIL: %s case did not explain that an executable binary was expected\n' "$mode" >&2
    cat "$error" >&2
    exit 1
  fi
  if ! grep -Fq '/cargo target/swift-bridge-smoke' "$error"; then
    printf 'FAIL: %s case did not report the expected binary path\n' "$mode" >&2
    cat "$error" >&2
    exit 1
  fi
  printf 'PASS: %s binary reports the expected path and executable requirement\n' "$mode"
}

assert_failure missing
assert_failure non-executable

run_case executable
if [[ "$case_status" -ne 0 ]]; then
  printf 'FAIL: executable case exited %s, expected 0\n' "$case_status" >&2
  cat "$error" >&2
  exit 1
fi
if [[ -s "$error" ]]; then
  printf 'FAIL: executable case wrote to stderr\n' >&2
  cat "$error" >&2
  exit 1
fi
printf 'PASS: executable binary succeeds\n'
