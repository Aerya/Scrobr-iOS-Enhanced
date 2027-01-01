#!/usr/bin/env bash
# Run only after promotion. Use the existing tested artifact and the source
# at its exact commit. The publishing tools come from the trusted checkout.
set -euo pipefail
sha=${1:?expected source commit}
digest=${2:?expected IPA digest}
repo=${GITHUB_REPOSITORY:?}
[[ "$sha" =~ ^[0-9a-f]{40}$ && "$digest" =~ ^[0-9a-f]{64}$ ]]
git merge-base --is-ancestor "$sha" origin/main
[[ $(sha256sum dist/Scrobr.ipa | cut -d' ' -f1) == "$digest" ]]
printf '%s  Scrobr.ipa\n' "$digest" > dist/Scrobr.ipa.sha256
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git show origin/main:altstore.json > "$tmp/previous.json"
previous=$(jq -er '.apps[0].versions[0].downloadURL | split("/")[-2]' "$tmp/previous.json")
[[ "$previous" =~ ^(ios-)?v[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9.-]+)?$ ]]
if [[ $(jq -r '.apps[0].versions[0].sha256' "$tmp/previous.json") == "$digest" ]]; then
  [[ $(git rev-parse "refs/tags/$previous^{commit}") == "$sha" ]]
  echo "Publication déjà effectuée pour $sha."
  exit 0
fi
[[ $(git rev-parse origin/main) == "$sha" ]]
tag=$(python3 scripts/ios_release.py prepare "$tmp/previous.json" "$repo" "$digest" "${DESCRIPTION:-}")
version=$(jq -er '.apps[0].versions[0].version' dist/altstore.json)
build=$(jq -er '.apps[0].versions[0].buildVersion' dist/altstore.json)
git archive --format=tar.gz -o dist/Scrobr-source.tar.gz "$sha"
notes="$tmp/notes.md"
if [[ -n ${RELEASE_NOTES:-} ]]; then
  cp "$RELEASE_NOTES" "$notes"
else
  cat > "$notes" <<NOTES
Scrobr iOS $version (build $build) intègre les changements de [Scrobr](https://github.com/driftywinds/scrobr) depuis la dernière publication iOS.

## Changements

NOTES
  git log --no-merges --format='- %s (%h)' "refs/tags/$previous..$sha" -- lib ios assets pubspec.yaml pubspec.lock > "$tmp/changes"
  if [[ -s "$tmp/changes" ]]; then
    head -n 25 "$tmp/changes" >> "$notes"
  else
    echo "Cette synchronisation ne modifie pas les fichiers de l’application iOS." >> "$notes"
  fi
  cat >> "$notes" <<NOTES

## Installation

Installez Scrobr.ipa avec AltStore Classic, SideStore ou Sideloadly. Conservez le widget et les App Groups. L’IPA nécessite une signature par votre outil d’installation. Les sources sont fournies sous licence AGPL-3.0.

[Historique complet](https://github.com/$repo/compare/$previous...$tag)
NOTES
fi
assets=(Scrobr.ipa Scrobr.ipa.sha256 Scrobr-source.tar.gz altstore.json)
if git show-ref --verify --quiet "refs/tags/$tag"; then
  # A retry after a failed feed push must not replace a published binary.
  [[ $(git rev-parse "refs/tags/$tag^{commit}") == "$sha" ]]
else
  gh release create "$tag" -R "$repo" --target "$sha" --title "Scrobr iOS $version (build $build)" \
    --notes-file "$notes" --latest "${assets[@]/#/dist/}"
fi
[[ $(git ls-remote origin "refs/tags/$tag" | cut -f1) == "$sha" ]]
gh release view "$tag" -R "$repo" --json isDraft,isPrerelease | jq -e '(.isDraft or .isPrerelease) | not'
gh release download "$tag" -R "$repo" -D "$tmp/remote"
for file in "${assets[@]:0:3}"; do
  cmp "dist/$file" "$tmp/remote/$file"
done
# Only the timestamp can differ on a retry.
for dir in dist "$tmp/remote"; do
  jq -S 'del(.apps[0].versions[0].date)' "$dir/altstore.json" > "$dir/check.json"
done
cmp dist/check.json "$tmp/remote/check.json"
git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
bash scripts/publish_altstore.sh "$tmp/remote/altstore.json"
