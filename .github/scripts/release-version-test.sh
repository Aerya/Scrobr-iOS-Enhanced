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
second=$(git rev-parse HEAD)
second_tag=dev-${second:0:8}
git tag "$second_tag"
check v1.13.10 v1.13.10 1.13.10 100005
check 1.13.10-beta v1.13.10-beta 1.13.10-beta 100004
check "$second_tag" "$second_tag" "$second_tag" 100004
check "$tag" "$tag" "$tag" 100002
[[ $(git rev-parse HEAD) == "$sha" ]]
GITHUB_REF_TYPE=tag GITHUB_REF_NAME="$tag" check "" "$tag" "$tag" 100002
check 1.13.7 v1.13.7 1.13.7 100003
git tag -d v1.13.8 v1.13.9 >/dev/null
check "$tag" "$tag" "$tag" 100002
git checkout -q --detach "$second"
git commit -qm third --allow-empty
check v1.13.8 v1.13.8 1.13.8 100007
git clone --quiet --no-local --depth 1 . shallow
if (cd shallow && bash "$script" v1.13.8 2>/dev/null); then exit 1; fi
git tag dev-0000000
for bad in dev-0000000 dev-missing vdev-abc 1.2; do
  if bash "$script" "$bad" 2>/dev/null; then exit 1; fi
done
echo "Release version checks passed"
