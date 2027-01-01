#!/usr/bin/env bash
# Accepts a release tag for release-notes.yml: v<major>.<minor>.<patch> or
# dev-<lowercase hex>, which is what the release workflows create.
set -euo pipefail
tag=${1:-}
if [[ ! $tag =~ ^(v[0-9]+\.[0-9]+\.[0-9]+|dev-[0-9a-f]+)$ ]]; then
  echo "Expected a v<major>.<minor>.<patch> or dev-<hex> tag" >&2
  exit 1
fi
printf '%s\n' "$tag"
