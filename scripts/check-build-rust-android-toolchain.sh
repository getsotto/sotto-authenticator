#!/usr/bin/env bash
# Checks that build-rust-android.sh installs the Android targets for, and runs
# `cargo ndk` with the Cargo of, the toolchain selected by rust-toolchain.toml,
# even when a standalone cargo is earlier on PATH. rustup and both cargo
# binaries are stubs in a temporary directory, so the check needs no Android
# NDK or Rust download.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/scripts/build-rust-android.sh"

# Read the channel the same way the build script does.
expected_toolchain="$(sed -n -E "s/^[[:space:]]*channel[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" "$root/rust-toolchain.toml")"
[ -n "$expected_toolchain" ] || {
  echo "FAIL: could not read channel from rust-toolchain.toml" >&2
  exit 1
}

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

standalone_bin="$work/standalone"
toolchain_bin="$work/toolchain/bin"
stub_bin="$work/stubs"
mkdir -p "$standalone_bin" "$toolchain_bin" "$stub_bin"

# Standalone cargo that must not run the NDK build.
cat >"$standalone_bin/cargo" <<'INNER'
#!/usr/bin/env bash
# The build script's cargo-ndk presence check is not the NDK build: answer it so the
# check reaches the toolchain selection, without needing cargo-ndk on this machine.
if [ "$1" = "ndk" ] && [ "$2" = "--version" ]; then
  echo "cargo-ndk 4.1.2"
  exit 0
fi
echo "FAIL: standalone cargo ran: cargo $*" >&2
exit 1
INNER

# Cargo that rustup reports for the repository toolchain.
cat >"$toolchain_bin/cargo" <<'INNER'
#!/usr/bin/env bash
echo "OK: toolchain cargo ran: cargo $*"
exit 0
INNER

# rustup stub. Target installs succeed only when they name the repository
# toolchain with --toolchain and list both Android targets. Other target
# installs are reported as FAIL lines and the caller's output is checked below.
cat >"$stub_bin/rustup" <<INNER
#!/usr/bin/env bash
if [ "\$1" = "target" ] && [ "\$2" = "add" ]; then
  if [ "\$3" = "--toolchain" ] && [ "\$4" = "$expected_toolchain" ] \\
    && [ "\$5" = "aarch64-linux-android" ] && [ "\$6" = "x86_64-linux-android" ] && [ "\$#" -eq 6 ]; then
    echo "OK: Android targets added to $expected_toolchain"
    exit 0
  fi
  echo "FAIL: rustup target add not for the repository toolchain: rustup \$*" >&2
  exit 0
fi
# Reports the toolchain cargo path for the repository toolchain only.
if [ "\$1" = "which" ] && [ "\$2" = "--toolchain" ] && [ "\$3" = "$expected_toolchain" ] && [ "\$4" = "cargo" ]; then
  echo "$toolchain_bin/cargo"
  exit 0
fi
echo "FAIL: unexpected rustup arguments: \$*" >&2
exit 1
INNER

chmod +x "$standalone_bin/cargo" "$toolchain_bin/cargo" "$stub_bin/rustup"

status=0
output="$(PATH="$standalone_bin:$stub_bin:$PATH" bash "$script" 2>&1)" || status=$?

if [ "$status" -ne 0 ] || grep -q 'FAIL:' <<<"$output"; then
  echo "$output" >&2
  [ "$status" -ne 0 ] || echo "FAIL: build script reported a stub failure" >&2
  exit 1
fi

case "$output" in
  *"OK: Android targets added to $expected_toolchain"*"OK: toolchain cargo ran: cargo ndk -t arm64-v8a -t x86_64"*) ;;
  *)
    echo "$output" >&2
    echo "FAIL: toolchain cargo did not run cargo ndk, or target installation was not verified" >&2
    exit 1
    ;;
esac

echo "OK: build-rust-android.sh uses toolchain $expected_toolchain for targets and cargo ndk"
