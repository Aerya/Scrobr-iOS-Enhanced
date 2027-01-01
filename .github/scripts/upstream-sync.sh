#!/usr/bin/env bash
set -euo pipefail

# The checkout stays on trusted main. Never run files from the merge with
# the write token. git merge-tree exits nonzero on any conflict.
protected=(.github/workflows .github/scripts/upstream-sync.sh scripts altstore.json)
case "${1:-}" in
  due)
    # Anchor in UTC, including across month and year boundaries.
    days=$(( ($(date -ud "$2" +%s) - $(date -ud 2027-01-01 +%s)) / 86400 ))
    (( days % 3 == 0 ))
    ;;
  prepare)
    base=$(git rev-parse HEAD)
    tip=$(git rev-parse "$2^{commit}")
    if [[ -n ${3:-} ]]; then
      if [[ ! $3 =~ ^[0-9a-f]{40}$ ]] || ! git merge-base --is-ancestor "$3" "$tip"; then
        echo "::error::Le commit doit appartenir à la branche main du dépôt d’origine."
        exit 1
      fi
      tip=$3
    fi
    if git merge-base --is-ancestor "$tip" "$base"; then
      echo "Aucune mise à jour disponible." >> "$GITHUB_STEP_SUMMARY"
      exit 0
    fi
    echo "Comparaison de $base avec $tip" >> "$GITHUB_STEP_SUMMARY"
    # With --no-messages the output is a tree ID followed only by conflicted
    # paths. Accept exactly the root README, never a partial list or a Git error.
    if merge=$(git merge-tree --write-tree --name-only --no-messages "$base" "$tip"); then
      tree=$merge
    else
      status=$?
      tree=${merge%%$'\n'*}
      if [[ $status != 1 || "$merge" != "$tree"$'\n'README.md ]]; then
        printf '%s\n' "$merge"
        echo "::error::Fusion impossible. Résolution manuelle nécessaire."
        exit 1
      fi
      git read-tree "$tree"
      git restore --source="$base" --staged -- README.md
      tree=$(git write-tree)
      git read-tree "$base"
      git diff --exit-code "$base" "$tree" -- README.md
      echo "Conflit limité à README.md, version intégrale du fork conservée." >> "$GITHUB_STEP_SUMMARY"
    fi

    # A GitHub Actions token cannot push new workflow definitions. Preserve
    # the fork's workflows, feed and privileged publishing tools, even on additions
    # and deletions. The upstream commit remains the second parent.
    if ! git diff --quiet "$base" "$tree" -- "${protected[@]}"; then
      echo "::warning::Fichiers réservés au fork, à examiner manuellement."
      git diff --name-status "$base" "$tree" -- "${protected[@]}" >> "$GITHUB_STEP_SUMMARY"
      git read-tree "$tree"
      git restore --source="$base" --staged -- "${protected[@]}"
      tree=$(git write-tree)
      git read-tree "$base"
      git diff --exit-code "$base" "$tree" -- "${protected[@]}"
    fi
    candidate=$(git commit-tree "$tree" -p "$base" -p "$tip" -m "chore: synchroniser Scrobr avec ${tip:0:12}")
    echo "candidate=$candidate" >> "$GITHUB_OUTPUT"
    ;;
  promote)
    candidate=$2
    # Require the exact tested commit and its first parent, including if
    # somebody updates or closes the PR during either build.
    [[ $(git rev-parse "$candidate^1") == "$GITHUB_SHA" ]]
    [[ $(git rev-parse origin/main) == "$GITHUB_SHA" ]]
    [[ $(git rev-parse origin/sync/upstream) == "$candidate" ]]
    git diff --exit-code "$GITHUB_SHA" "$candidate" -- "${protected[@]}"
    status=$(gh api "repos/$GITHUB_REPOSITORY/pulls/$3" \
      --jq '[.state,.draft,.base.ref,.base.sha,.head.repo.full_name,.head.ref,.head.sha,.mergeable,(.mergeable_state == "clean" or .mergeable_state == "unstable")] | @tsv')
    expected=$(printf 'open\tfalse\tmain\t%s\t%s\tsync/upstream\t%s\ttrue\ttrue' "$GITHUB_SHA" "$GITHUB_REPOSITORY" "$candidate")
    [[ "$status" == "$expected" ]] || { echo "::error::PR modifiée, bloquée ou en conflit."; exit 1; }
    # Bot PRs can show "unstable" while duplicate pull_request workflows
    # await manual approval. The mandatory builds ran via workflow_call.
    failed=$(gh api --paginate "repos/$GITHUB_REPOSITORY/commits/$candidate/check-runs?per_page=100" \
      --jq '.check_runs[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "timed_out" or .conclusion == "startup_failure") | .id')
    [[ -z "$failed" ]] || { echo "::error::Autre contrôle en échec."; exit 1; }
    # The lease rejects even a last-second base change. First-parent check
    # above guarantees this update can only fast-forward main.
    git push --force-with-lease="refs/heads/main:$GITHUB_SHA" origin "$candidate:refs/heads/main"
    ;;
  *) exit 2 ;;
esac
