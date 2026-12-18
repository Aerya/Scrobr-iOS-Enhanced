#!/usr/bin/env bash
# Publish only the feed. The moving altstore tag keeps the old raw URL working.
set -euo pipefail
feed=${1:?expected altstore.json}
python3 - "$feed" <<'PY'
import json, sys
from pathlib import Path
source = json.loads(Path(sys.argv[1]).read_text())
if (source.get("identifier") != "net.aerya.scrobr.source"
        or not source["sourceURL"].endswith("/main/altstore.json")
        or not source["apps"][0]["versions"]):
    raise SystemExit("Invalid Scrobr feed")
PY
index_dir=$(mktemp -d)
trap 'rm -r "$index_dir"' EXIT
export GIT_INDEX_FILE="$index_dir/index"
blob=$(git hash-object -w -- "$feed")

base=$(git rev-parse --verify 'refs/remotes/origin/main^{commit}')
git read-tree "$base"
git update-index --add --cacheinfo "100644,$blob,altstore.json"
tree=$(git write-tree)
commit=$base
if [[ "$tree" != "$(git rev-parse "$base^{tree}")" ]]; then
  commit=$(git commit-tree "$tree" -p "$base" -m 'release: actualiser la source AltStore et SideStore')
fi

# Never overwrite an unrelated tag or an update published after checkout.
alias_ref=refs/tags/altstore
previous=
if git show-ref --verify --quiet "$alias_ref"; then
  previous=$(git rev-parse --verify "$alias_ref")
  git merge-base --is-ancestor "$previous" "$base"
fi
git push --atomic --force-with-lease="$alias_ref:$previous" origin \
  "$commit:refs/heads/main" "$commit:$alias_ref"
