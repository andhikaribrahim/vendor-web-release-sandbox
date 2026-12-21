#!/usr/bin/env bash
# Compute the next semver version from the PR titles going into a release.
# Usage: next-version.sh <base-version> <branch>... [-R owner/repo]
# Reads merged PRs into each <branch> and sub-PRs merged into their feature
# branches (any head except production, release-*, develop, dev, main, master).
# Prints the next version, the winning bump and the reason per PR.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=SCRIPTDIR/pr-title.sh
source "$here/pr-title.sh"

usage() {
  sed -n '2,6p' "$0"
}

base_ver=""
repo=""
branches=()
while [ $# -gt 0 ]; do
  case "$1" in
    -R)
      [ $# -ge 2 ] || { usage >&2; exit 2; }
      repo="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
    *)
      if [ -z "$base_ver" ]; then
        base_ver="$1"
      else
        branches+=("$1")
      fi
      shift
      ;;
  esac
done

if [ -z "$base_ver" ] || [ ${#branches[@]} -eq 0 ]; then
  usage >&2
  exit 2
fi
base_ver="${base_ver#v}"
if [[ ! "$base_ver" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
  echo "invalid base version: $base_ver (expected MAJOR.MINOR.PATCH)" >&2
  exit 2
fi
maj="${BASH_REMATCH[1]}"
min="${BASH_REMATCH[2]}"
pat="${BASH_REMATCH[3]}"

[ -n "$repo" ] || repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)

is_feature_branch() {
  case "$1" in
    ""|production|release-*|develop|dev|main|master) return 1 ;;
    *) return 0 ;;
  esac
}

declare -A seen_branches=()
declare -A seen_prs=()
queue=("${branches[@]}")
pr_file=$(mktemp)
trap 'rm -f "$pr_file"' EXIT

# Breadth-first over the branches going into the release, recursing into the
# feature branches that merged into them (sub-PRs).
while [ ${#queue[@]} -gt 0 ]; do
  branch="${queue[0]}"
  queue=("${queue[@]:1}")
  [ -z "${seen_branches[$branch]:-}" ] || continue
  seen_branches[$branch]=1
  json=$(gh pr list -R "$repo" --base "$branch" --state merged --limit 200 \
    --json number,title,body,headRefName,baseRefName,url)
  while IFS=$'\t' read -r num base head title body url; do
    [ -n "$num" ] || continue
    [ -z "${seen_prs[$num]:-}" ] || continue
    seen_prs[$num]=1
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$num" "$base" "$head" "$title" "$body" "$url" >> "$pr_file"
    if is_feature_branch "$head"; then
      queue+=("$head")
    fi
  done < <(jq -r '.[] | [.number, (.baseRefName // ""), (.headRefName // ""), .title,
    ((.body // "") | gsub("[\r\n\t]"; " ")), (.url // "")] | @tsv' <<<"$json")
done

bump="patch"
bump_rank=1
count=0
reasons=()
while IFS=$'\t' read -r num base head title body url; do
  [ -n "$num" ] || continue
  count=$((count + 1))
  if ! pr_bump=$(pr_title_bump "$title" "$body"); then
    echo "error: PR #$num has an invalid title: $title" >&2
    echo "expected: <type>[!]: @<user> <summary> (summary required)" >&2
    exit 1
  fi
  reason=$(pr_title_reason "$title" "$body")
  case "$pr_bump" in
    major) rank=3 ;;
    minor) rank=2 ;;
    *) rank=1 ;;
  esac
  if [ "$rank" -gt "$bump_rank" ]; then
    bump_rank=$rank
    bump=$pr_bump
  fi
  reasons+=("$(printf '  #%s %s (%s) %s -> %s: %s' "$num" "$pr_bump" "$reason" "$head" "$base" "$title")")
done < "$pr_file"

case "$bump" in
  major) next="$((maj + 1)).0.0" ;;
  minor) next="${maj}.$((min + 1)).0" ;;
  patch) next="${maj}.${min}.$((pat + 1))" ;;
esac

printf 'next-version: %s\n' "$next"
printf 'base-version: %s\n' "$base_ver"
printf 'bump: %s\n' "$bump"
if [ "$count" -eq 0 ]; then
  printf 'reasons: (no merged PRs found; every release gets at least a patch)\n'
else
  printf 'reasons (%d PRs):\n' "$count"
  printf '%s\n' "${reasons[@]}"
fi
