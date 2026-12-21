#!/usr/bin/env bash
# Verify merged PRs used "Create a merge commit" (merge commit has 2 parents), not squash/rebase.
# Usage: check-merge-commit.sh <pr-number>... [-R owner/repo]
# Exit 0 = every PR was merged with a merge commit; 1 = at least one was not (or not merged); 2 = usage error.
set -euo pipefail

repo=""
prs=()
while [ $# -gt 0 ]; do
  case "$1" in
    -R)
      [ $# -ge 2 ] || { echo "usage: check-merge-commit.sh <pr>... [-R owner/repo]" >&2; exit 2; }
      repo="$2"
      shift 2
      ;;
    -*)
      echo "usage: check-merge-commit.sh <pr>... [-R owner/repo]" >&2
      exit 2
      ;;
    *)
      prs+=("$1")
      shift
      ;;
  esac
done
[ "${#prs[@]}" -gt 0 ] || { echo "usage: check-merge-commit.sh <pr>... [-R owner/repo]" >&2; exit 2; }
[ -n "$repo" ] || repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)

bad=0
for n in "${prs[@]}"; do
  read -r state sha base head < <(gh pr view "$n" -R "$repo" --json state,mergeCommit,baseRefName,headRefName \
    -q '[.state, (.mergeCommit.oid // "-"), .baseRefName, .headRefName] | @tsv')
  if [ "$state" != MERGED ]; then
    echo "#$n $head -> $base: $state (not merged yet)"
    bad=1
    continue
  fi
  if [ "$sha" = "-" ]; then
    echo "#$n $head -> $base: NOT A MERGE COMMIT (no merge commit recorded) - squashed or rebased"
    bad=1
    continue
  fi
  parents=$(gh api "repos/$repo/commits/$sha" -q '.parents | length')
  if [ "$parents" -ge 2 ]; then
    echo "#$n $head -> $base: OK merge commit ${sha:0:8} ($parents parents)"
  else
    echo "#$n $head -> $base: NOT A MERGE COMMIT ${sha:0:8} ($parents parent) - squashed or rebased"
    bad=1
  fi
done
exit "$bad"
