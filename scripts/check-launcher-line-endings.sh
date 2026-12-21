#!/usr/bin/env bash
# Checks that the Unix launchers have an eol=lf attribute, and that a checkout
# made with core.autocrlf=true writes them with LF endings, so the shebang works.
set -euo pipefail

# Resolve the repository from this script's location, not the caller's directory.
script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
repo_root=$(git -C "$script_dir" rev-parse --show-toplevel)
cd "$repo_root"

paths=()
while IFS= read -r line; do
  paths+=("$line")
done < <(git ls-files -- ':(glob)scripts/*.sh' ':(literal)apps/android/gradlew')
if [ "${#paths[@]}" -eq 0 ]; then
  echo "FAIL: no Unix launchers found in the index"
  exit 1
fi

status=0
for path in "${paths[@]}"; do
  value=$(git check-attr eol -- "$path" | sed 's/.*: eol: //')
  if [ "$value" != "lf" ]; then
    echo "FAIL: $path eol attribute is '$value', expected 'lf'"
    status=1
  fi
done

# Check the actual working-tree bytes of a simulated core.autocrlf=true checkout
# of the indexed launchers, rather than only the attributes.
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
git -c core.autocrlf=true checkout-index --prefix="$tmp/" -- "${paths[@]}"
for path in "${paths[@]}"; do
  if grep -q $'\r' -- "$tmp/$path"; then
    echo "FAIL: $path has CRLF endings in a core.autocrlf=true checkout, expected 'w/lf'"
    status=1
  fi
done

if [ "$status" -eq 0 ]; then
  echo "OK: all Unix launchers have eol=lf and w/lf in a core.autocrlf=true checkout"
fi
exit "$status"
