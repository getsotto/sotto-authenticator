#!/usr/bin/env bash
# Regression test: check-recovery-android.sh must name the missing SDK
# package and exit nonzero before compiling, using a temporary SDK and a
# stub adb, so no device or emulator is needed.
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
probe="$script_dir/check-recovery-android.sh"
work="$(mktemp -d)"
cleanup() {
  rm -r "$work"
}
trap cleanup EXIT

sdk="$work/sdk"
mkdir -p "$sdk/platform-tools"
cat > "$sdk/platform-tools/adb" <<'ADB'
#!/usr/bin/env bash
echo 37
ADB
chmod +x "$sdk/platform-tools/adb"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

# Case 1: platform JAR absent.
set +e
out="$(ANDROID_HOME="$sdk" bash "$probe" fixture 2>&1)"
status=$?
set -e
if [[ $status -eq 0 ]]; then
  fail "expected nonzero exit with missing platform JAR"
fi
if [[ "$out" != *"platforms;android-37.0"* ]] || [[ "$out" != *"$sdk/platforms/android-37.0/android.jar"* ]]; then
  fail "expected output to name platforms;android-37.0 and the JAR path, got: $out"
fi

# Case 2: platform JAR present, D8 absent.
mkdir -p "$sdk/platforms/android-37.0"
: > "$sdk/platforms/android-37.0/android.jar"
set +e
out="$(ANDROID_HOME="$sdk" bash "$probe" fixture 2>&1)"
status=$?
set -e
if [[ $status -eq 0 ]]; then
  fail "expected nonzero exit with missing D8"
fi
if [[ "$out" != *"build-tools;37.0.0"* ]] || [[ "$out" != *"$sdk/build-tools/37.0.0/d8"* ]]; then
  fail "expected output to name build-tools;37.0.0 and the D8 path, got: $out"
fi

echo "PASS: check-recovery-android.sh reports missing SDK packages"
