#!/usr/bin/env bash
# Use local git remotes and a fake release service, never a live token.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GITHUB_REPOSITORY=example/fork
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.org
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.org
export STORE="$tmp/storage"
mkdir "$STORE"
git init -q --bare -b main "$tmp/remote"
git init -q -b main "$tmp/client"
cp -R scripts "$tmp/client"
cd "$tmp/client"
git remote add origin ../remote
mkdir dist
cat > altstore.json <<'JSON'
{"identifier":"net.aerya.scrobr.source","apps":[{"bundleIdentifier":"net.aerya.scrobr","versions":[
{"version":"1.0.0","buildVersion":"8","downloadURL":"https://example.org/ios-v1.0.0/Scrobr.ipa","sha256":"old"}]}]}
JSON
git add altstore.json
git commit -qm initial
git tag ios-v1.0.0
git tag altstore
git commit -qm sync --allow-empty
git push -q origin main --tags
sha=$(git rev-parse HEAD)
python3 - <<'PY'
from zipfile import ZipFile
from plistlib import dumps
with ZipFile("dist/Scrobr.ipa","w") as archive:
    for folder,suffix in [("",""), ("PlugIns/ScrobrWidget.appex/",".CalendarWidget")]:
        archive.writestr("Payload/Runner.app/"+folder+"Info.plist", dumps({
            "CFBundleIdentifier":"net.aerya.scrobr"+suffix, "CFBundleShortVersionString":"1.0.0",
            "CFBundleVersion":"9", "MinimumOSVersion":"15.0"}))
PY
digest=$(sha256sum dist/Scrobr.ipa | cut -d' ' -f1)
cat > "$tmp/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ $1 == release && $3 == ios-v1.0.0-build.9 ]]
case "$2" in
  create)
    [[ $6 == --target && $7 == "$(git rev-parse HEAD)" ]]
    git tag "$3" "$7"
    git push -q origin "refs/tags/$3"
    cp "${@: -4}" "$STORE/"
    ;;
  view) echo '{"isDraft":false,"isPrerelease":false}' ;;
  download)
    mkdir -p "$7"
    cp "$STORE"/* "$7/"
    if [[ -n ${CORRUPT:-} ]]; then echo invalid >> "$7/Scrobr.ipa"; fi
    ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$tmp/gh"
export PATH="$tmp:$PATH"
if CORRUPT=1 bash scripts/publish_sync.sh "$sha" "$digest" > "$tmp/log" 2>&1; then exit 1; fi
[[ $(git rev-parse origin/main) == "$sha" ]]
git show-ref --verify --quiet refs/tags/ios-v1.0.0-build.9
bash scripts/publish_sync.sh "$sha" "$digest"
published=$(git rev-parse origin/main)
[[ "$published" != "$sha" ]]
[[ $(git --git-dir=../remote rev-parse refs/tags/altstore) == "$published" ]]
git show origin/main:altstore.json | cmp - "$STORE/altstore.json"
bash scripts/publish_sync.sh "$sha" "$digest"
[[ $(git rev-parse origin/main) == "$published" ]]
echo "Publication and retry checks passed"
