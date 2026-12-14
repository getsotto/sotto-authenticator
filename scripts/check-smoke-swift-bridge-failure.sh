#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT

cat >"$scratch_dir/bash_env" <<'STUB'
cargo() {
  echo "error: could not load Cargo configuration" >&2
  return 101
}
STUB

set +e
BASH_ENV="$scratch_dir/bash_env" "$repo_root/scripts/smoke-swift-bridge.sh"   >"$scratch_dir/output" 2>&1
status=$?
set -e

if [[ $status -ne 101 ]]; then
  cat "$scratch_dir/output" >&2
  echo "Expected cargo's exit status 101, got $status" >&2
  exit 1
fi
if ! grep -Fq "error: could not load Cargo configuration" "$scratch_dir/output"; then
  cat "$scratch_dir/output" >&2
  echo "Expected Cargo's diagnostic to reach the caller" >&2
  exit 1
fi
if grep -Eq "Traceback|JSONDecodeError" "$scratch_dir/output"; then
  cat "$scratch_dir/output" >&2
  echo "Cargo's error was replaced by a Python traceback" >&2
  exit 1
fi

echo "Cargo metadata failure preserves its diagnostic and exit status"
