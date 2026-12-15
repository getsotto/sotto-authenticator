#!/usr/bin/env bash
# Checks the Maven mirror script's argument handling with a stub Gradle wrapper,
# so the check needs no JDK, Gradle distribution or Android SDK.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch_dir="$(mktemp -d)"
trap 'rm -rf "$scratch_dir"' EXIT

mkdir -p "$scratch_dir/scripts" "$scratch_dir/apps/android"
cp "$repo_root/scripts/check-android-maven-mirror.sh" "$scratch_dir/scripts/"
cp "$repo_root/scripts/android-maven-mirror.init.gradle" "$scratch_dir/scripts/"

gradle_calls="$scratch_dir/gradle-calls"
cat > "$scratch_dir/apps/android/gradlew" <<'SH'
#!/usr/bin/env bash
# Records each call and prints what the init script would report for the
# current SOTTO_MAVEN_CENTRAL_MIRROR value.
echo called >> "$GRADLE_CALLS"
url="https://repo.maven.apache.org/maven2/"
if [[ -n "${SOTTO_MAVEN_CENTRAL_MIRROR// /}" ]]; then
  url="$SOTTO_MAVEN_CENTRAL_MIRROR"
fi
echo "SOTTO_REPO_PRINTED"
echo "SOTTO_REPO pluginManagement $url"
echo "SOTTO_REPO dependencyResolutionManagement $url"
SH
chmod +x "$scratch_dir/apps/android/gradlew"

export GRADLE_CALLS="$gradle_calls"
output="$scratch_dir/output"
error="$scratch_dir/error"
status=0

run_script() {
  : > "$gradle_calls"
  if "$scratch_dir/scripts/check-android-maven-mirror.sh" "$@" >"$output" 2>"$error"; then
    status=0
  else
    status=$?
  fi
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

gradle_call_count() {
  wc -l < "$gradle_calls" | tr -d ' '
}

for flag in --help -h; do
  run_script "$flag"
  [[ "$status" -eq 0 ]] || fail "$flag exited $status, expected 0"
  grep -Fq 'Usage:' "$output" || fail "$flag did not print usage on stdout"
  grep -Fq 'SOTTO_MAVEN_CENTRAL_MIRROR' "$output" || fail "$flag did not explain the mirror setting"
  grep -Fq 'Gradle' "$output" || fail "$flag did not explain the Gradle prerequisites"
  [[ ! -s "$error" ]] || fail "$flag wrote to stderr"
  [[ "$(gradle_call_count)" -eq 0 ]] || fail "$flag started Gradle"
  printf 'PASS: %s prints usage without starting Gradle\n' "$flag"
done

run_script --check
[[ "$status" -ne 0 ]] || fail "an unknown argument exited 0"
grep -Fq 'Unknown argument: --check' "$error" || fail "an unknown argument was not reported on stderr"
grep -Fq 'Usage:' "$error" || fail "an unknown argument did not print usage on stderr"
[[ ! -s "$output" ]] || fail "an unknown argument wrote to stdout"
[[ "$(gradle_call_count)" -eq 0 ]] || fail "an unknown argument started Gradle"
printf 'PASS: an unknown argument fails with usage on stderr before Gradle\n'

run_script
[[ "$status" -eq 0 ]] || fail "running without arguments exited $status: $(cat "$error")"
[[ "$(gradle_call_count)" -eq 4 ]] || fail "running without arguments made $(gradle_call_count) Gradle calls, expected 4"
printf 'PASS: no arguments still runs the four Gradle cases\n'
