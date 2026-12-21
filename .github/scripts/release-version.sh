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
  stable=0
elif [[ $raw =~ ^v?[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.-]+)?$ ]]; then
  version=${raw#v}
  tag=v$version
  stable=0
  if [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then stable=1; fi
else
  echo "Expected dev-<commit> or a numbered version" >&2
  exit 1
fi
# Each descendant adds at least one reachable commit, even across merges.
# Reserve the odd code for a stable build of the same source. The offset
# clears legacy release codes, including Flutter's per-ABI increments.
if [[ $(git rev-parse --is-shallow-repository) != false ]]; then
  echo "Version codes require full history" >&2
  exit 1
fi
count=$(git rev-list --count HEAD)
build_number=$((100000 + 2 * count + stable))
if (( build_number > 2100000000 )); then
  echo "Android version code limit exceeded" >&2
  exit 1
fi
printf 'tag=%s\nversion=%s\nbuild_number=%s\n' "$tag" "$version" "$build_number" >> "$GITHUB_OUTPUT"
