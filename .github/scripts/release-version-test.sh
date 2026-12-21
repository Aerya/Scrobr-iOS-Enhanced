#!/usr/bin/env bash
set -euo pipefail
script="$PWD/.github/scripts/release-version.sh"
tmp=$(mktemp -d)
cd "$tmp"
git init -q
git config user.name Tester
git config user.email tester@example.test
git commit -qm baseline --allow-empty
git tag v1.13.8
git tag v1.13.9
git tag v1.13.10-beta
sha=$(git rev-parse HEAD)
tag=dev-${sha:0:8}
git tag -a "$tag" -m dev
git commit -qm subsequent --allow-empty
git tag v1.13.10
export GITHUB_OUTPUT="$tmp/output"
check() {
  : > "$GITHUB_OUTPUT"
  bash "$script" "$1"
  grep -Fxq "tag=$2" "$GITHUB_OUTPUT"
  grep -Fxq "version=$3" "$GITHUB_OUTPUT"
  grep -Fxq "build_number=$4" "$GITHUB_OUTPUT"
}
check v1.13.10 v1.13.10 1.13.10 11310
check 1.13.9 v1.13.9 1.13.9 11309
check "$tag" "$tag" "$tag" 11309
[[ $(git rev-parse HEAD) == "$sha" ]]
GITHUB_REF_TYPE=tag GITHUB_REF_NAME="$tag" check "" "$tag" "$tag" 11309
git tag dev-0000000
for bad in dev-0000000 dev-missing vdev-abc 1.2; do
  if bash "$script" "$bad" 2>/dev/null; then exit 1; fi
done
echo "Release version checks passed"
