#!/usr/bin/env bash
# Run from the workflow checkout with full tag history, before Flutter setup.
set -euo pipefail
raw=${1:-}
if [[ -z $raw && ${GITHUB_REF_TYPE:-} == tag ]]; then raw=$GITHUB_REF_NAME; fi
if [[ $raw =~ ^dev-([0-9a-f]{7,40})$ ]]; then
  prefix=${BASH_REMATCH[1]}
  sha=$(git rev-parse --verify "refs/tags/$raw^{commit}")
  if [[ $sha != "$prefix"* ]]; then
    echo "Dev tag does not match its commit" >&2
    exit 1
  fi
  # Dispatches can build an older green tag from the current workflow.
  git checkout --quiet --detach "$sha"
  version=$raw
  tag=$raw
  base=$(git tag --merged HEAD --sort=-version:refname | awk '/^v[0-9]+\.[0-9]+\.[0-9]+$/ && !found {print substr($0,2); found=1}')
  if [[ -z $base ]]; then echo "No numbered ancestor release" >&2; exit 1; fi
elif [[ $raw =~ ^v?[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.-]+)?$ ]]; then
  version=${raw#v}
  tag=v$version
  base=${version%%-*}
else
  echo "Expected dev-<commit> or a numbered version" >&2
  exit 1
fi
IFS=. read -r major minor patch <<< "$base"
build_number=$((10#$major * 10000 + 10#$minor * 100 + 10#$patch))
printf 'tag=%s\nversion=%s\nbuild_number=%s\n' "$tag" "$version" "$build_number" >> "$GITHUB_OUTPUT"
