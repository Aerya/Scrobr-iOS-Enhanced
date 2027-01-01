#!/usr/bin/env bash
set -euo pipefail
script="$PWD/.github/scripts/release-notes-tag.sh"
check() {
  local out
  out=$(bash "$script" "$1")
  [[ $out == "$1" ]]
}
check v1.13.4
check v0.0.1
check v10.2.30
check dev-a
check dev-0f9c2ab
check dev-deadbeef
check dev-08a1
for bad in "" v1.2 v1.2.3-beta v1.2.3.4 V1.2.3 1.2.3 dev-ABC dev- \
  "v1.2.3
v1.2.4" 'v1.2.3;id' '$(id)' '-n' 'v1.2.3 dev-a'; do
  if bash "$script" "$bad" 2>/dev/null; then exit 1; fi
done
if bash "$script" >/dev/null 2>&1; then exit 1; fi
echo "Release notes tag checks passed"
