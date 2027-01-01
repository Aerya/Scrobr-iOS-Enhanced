#!/usr/bin/env bash
set -euo pipefail

script="$PWD/.github/scripts/upstream-sync.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GITHUB_OUTPUT="$tmp/out" GITHUB_STEP_SUMMARY="$tmp/summary"
export GITHUB_REPOSITORY=example/fork
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.org
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.org

# Jan 31 and Feb 3 are three days apart, as are Dec 30 and Jan 2.
for day in 2027-01-01 2027-01-31 2027-02-03 2027-12-30 2028-01-02; do
  bash "$script" due "$day"
done
for day in 2027-01-02 2027-02-01 2027-02-02 2028-01-01; do
  if bash "$script" due "$day"; then exit 1; fi
done

git init -q -b main fork
git init -q --bare -b main origin
cd fork
git remote add origin ../origin
mkdir -p .github/workflows .github/scripts
echo original > .github/workflows/ci.yml
mkdir -p scripts
echo original > scripts/publish_sync.sh
echo original > altstore.json
echo original > shared
printf 'base\nline 2\nline 3\nline 4\nend\n' > README.md
git add .
git commit -qm initial
git branch upstream
echo ios > .github/workflows/ios.yml
echo local > .github/scripts/upstream-sync.sh
echo fork > shared
sed -i '1s/base/fork/' README.md
git add .
git commit -qm fork
GITHUB_SHA=$(git rev-parse HEAD)
export GITHUB_SHA
git push -q origin main
bash "$script" prepare upstream
[[ ! -s "$GITHUB_OUTPUT" ]]

git switch -q upstream
sed -i '1s/base/upstream/;5s/end/other/' README.md
echo modified > scripts/publish_sync.sh
echo modified > altstore.json
echo modified > .github/workflows/ci.yml
echo added > .github/workflows/new.yml
mkdir -p .github/scripts
echo upstream > .github/scripts/other.sh
echo updated > app
git add .
git commit -qm update
git switch -q main
bash "$script" prepare upstream > "$tmp/log"
candidate=$(cut -d= -f2 "$GITHUB_OUTPUT")
git diff --exit-code main "$candidate" -- .github/workflows .github/scripts/upstream-sync.sh scripts altstore.json
git diff --exit-code main "$candidate" -- README.md
grep -q 'Conflit limité à README.md' "$GITHUB_STEP_SUMMARY"
git merge-base --is-ancestor upstream "$candidate"
[[ $(git show "$candidate:app") == updated ]]
[[ $(git show "$candidate:shared") == fork ]]
git push -q origin "$candidate:refs/heads/sync/upstream"

# A clean change still follows Git's normal merge. A nested README conflict
# is not covered by the exception, even alongside a root README conflict.
git switch -qc clean upstream
sed -i '1s/upstream/base/' README.md
git commit -qam clean
git switch -q main
: > "$GITHUB_OUTPUT"
bash "$script" prepare clean > "$tmp/log"
clean=$(cut -d= -f2 "$GITHUB_OUTPUT")
[[ $(git show "$clean:README.md") == "$(printf 'fork\nline 2\nline 3\nline 4\nother')" ]]
git switch -qc nested upstream
mkdir -p docs
echo upstream > docs/README.md
git add docs/README.md
git commit -qm nested
git switch -q main
: > "$GITHUB_OUTPUT"
if bash "$script" prepare nested main > "$tmp/log"; then exit 1; fi
if bash "$script" prepare nested "$GITHUB_SHA" > "$tmp/log"; then exit 1; fi
[[ ! -s "$GITHUB_OUTPUT" ]]
bash "$script" prepare nested "$(git rev-parse upstream)" > "$tmp/log"
selected=$(cut -d= -f2 "$GITHUB_OUTPUT")
[[ $(git rev-parse "$selected^2") == "$(git rev-parse upstream)" ]]
git diff --exit-code "$candidate" "$selected"
git switch -qc local-docs main
mkdir -p docs
echo fork > docs/README.md
git add docs/README.md
git commit -qm nested
: > "$GITHUB_OUTPUT"
if bash "$script" prepare nested > "$tmp/log"; then exit 1; fi
[[ ! -s "$GITHUB_OUTPUT" ]]
git switch -q main

# Stub only the PR metadata. Pushes and lease checks use a real bare repo.
cat > "$tmp/gh" <<'STUB'
#!/usr/bin/env bash
if [[ "$1" == api && "$2" == --paginate ]]; then
  echo "${failed_check:-}"
  exit 0
fi
printf 'open\tfalse\tmain\t%s\t%s\tsync/upstream\t%s\ttrue\t%s\n' "$GITHUB_SHA" "$GITHUB_REPOSITORY" "$candidate" "$state"
STUB
chmod +x "$tmp/gh"
export PATH="$tmp:$PATH" candidate
if state=false bash "$script" promote "$candidate" 1 > "$tmp/log"; then exit 1; fi
if failed_check=123 state=true bash "$script" promote "$candidate" 1 > "$tmp/log"; then exit 1; fi
if state=true bash "$script" promote "$GITHUB_SHA" 1; then exit 1; fi
git commit -qm moved --allow-empty
git push -q origin main
if state=true bash "$script" promote "$candidate" 1; then exit 1; fi
git switch -q upstream
echo conflict > shared
git commit -qam conflict
git switch -q main
: > "$GITHUB_OUTPUT"
if bash "$script" prepare upstream > "$tmp/log"; then exit 1; fi
[[ ! -s "$GITHUB_OUTPUT" ]]

git push -q --force-with-lease origin "$GITHUB_SHA:refs/heads/main"
state=true bash "$script" promote "$candidate" 1
[[ $(git --git-dir=../origin rev-parse main) == "$candidate" ]]
echo "Upstream sync checks passed"
