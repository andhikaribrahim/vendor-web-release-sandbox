#!/usr/bin/env bash
# Create the GitHub release for a merged release PR (release-v<ver> -> production).
# Must run in a checkout of production with package.json at the repo root.
# Usage: publish-github-release.sh <head-ref>
# Env: GITHUB_REPOSITORY (required, or resolves via gh repo view), GH_TOKEN, GITHUB_STEP_SUMMARY.
set -euo pipefail

usage() { echo "usage: publish-github-release.sh <head-ref>" >&2; exit 2; }

summary() {
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '%s\n' "$*" | tee -a "$GITHUB_STEP_SUMMARY"
  else
    printf '%s\n' "$*"
  fi
}

die() {
  echo "error: $*" >&2
  summary ""
  summary "**Release publish failed:** $*"
  exit 1
}

repo_name() {
  if [ -n "${GITHUB_REPOSITORY:-}" ]; then
    printf '%s' "$GITHUB_REPOSITORY"
  else
    gh repo view --json nameWithOwner -q .nameWithOwner
  fi
}

# 0 = release exists, 1 = release does not exist, 2 = hard error (message in RELEASE_CHECK_ERROR).
release_exists() {
  local repo="$1" tag="$2" out rc=0
  RELEASE_CHECK_ERROR=""
  out=$(gh api "repos/$repo/releases/tags/$tag" --jq .tag_name 2>&1) || rc=$?
  if [ "$rc" -eq 0 ]; then return 0; fi
  if grep -q 'HTTP 404' <<<"$out"; then return 1; fi
  RELEASE_CHECK_ERROR="could not check whether release $tag exists: $out"
  return 2
}

write_release_summary() {
  local repo="$1" tag="$2" result="$3" pkg_version="$4" json latest_tag rlatest
  json=$(gh release view "$tag" -R "$repo" \
    --json tagName,name,isDraft,isPrerelease,targetCommitish,publishedAt,url,body) \
    || die "could not read back release $tag"
  latest_tag=$(gh api "repos/$repo/releases/latest" --jq .tag_name) \
    || die "could not read back the latest release"
  local rtag rname rdraft rpre rtarget rpub rurl rbody
  rtag=$(jq -r '.tagName // ""' <<<"$json")
  rname=$(jq -r '.name // ""' <<<"$json")
  rdraft=$(jq -r '.isDraft' <<<"$json")
  rpre=$(jq -r '.isPrerelease' <<<"$json")
  rtarget=$(jq -r '.targetCommitish // ""' <<<"$json")
  rpub=$(jq -r '.publishedAt // ""' <<<"$json")
  rurl=$(jq -r '.url // ""' <<<"$json")
  rbody=$(jq -r '.body // ""' <<<"$json")

  [ "$rtag" = "$tag" ] || die "read-back returned tag '$rtag', expected '$tag'"
  [ "$rdraft" = "false" ] || die "read-back says release $tag is a draft"
  [ "$latest_tag" = "$tag" ] || die "read-back says latest release is '$latest_tag', expected '$tag'"
  rlatest="true"

  summary "## GitHub release $tag"
  summary ""
  summary "- Result: $result"
  summary "- Tag: \`$rtag\`"
  summary "- Title: \`$rname\`"
  summary "- Latest: \`$rlatest\`"
  summary "- Draft: \`$rdraft\`"
  summary "- Prerelease: \`$rpre\`"
  summary "- Target: \`$rtarget\`"
  summary "- Published at: \`$rpub\`"
  summary "- URL: $rurl"
  summary "- package.json version on production: \`$pkg_version\`"
  summary ""
  summary "### Generated release notes"
  summary ""
  summary "$rbody"
}

main() {
  [ $# -eq 1 ] || usage
  local head_ref="$1" version tag repo pkg_version

  if [[ ! "$head_ref" =~ ^release-v([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
    die "head branch '$head_ref' is not a release-v<major>.<minor>.<patch> branch"
  fi
  version="${BASH_REMATCH[1]}"
  tag="v$version"

  [ -f package.json ] || die "package.json not found in $(pwd)"
  pkg_version=$(jq -r '.version // empty' package.json)
  [ -n "$pkg_version" ] || die "package.json has no version field"
  if [ "$pkg_version" != "$version" ]; then
    die "version mismatch: branch $head_ref expects $version, but package.json on production is $pkg_version"
  fi

  repo=$(repo_name)
  [ -n "$repo" ] || die "could not determine repository name"

  local ex_rc=0
  release_exists "$repo" "$tag" || ex_rc=$?
  [ "$ex_rc" -ne 2 ] || die "$RELEASE_CHECK_ERROR"
  if [ "$ex_rc" -eq 0 ]; then
    echo "::notice::Release $tag already exists; skipping creation"
    write_release_summary "$repo" "$tag" "skipped (release already exists)" "$pkg_version"
    exit 0
  fi

  local create_out rc=0
  create_out=$(gh release create "$tag" \
    --repo "$repo" \
    --target production \
    --title "$tag" \
    --generate-notes \
    --latest 2>&1) || rc=$?
  if [ "$rc" -ne 0 ]; then
    # A concurrent run may have created the release between the check and the create.
    ex_rc=0
    release_exists "$repo" "$tag" || ex_rc=$?
    [ "$ex_rc" -ne 2 ] || die "$RELEASE_CHECK_ERROR"
    if [ "$ex_rc" -eq 0 ]; then
      echo "::notice::Release $tag already exists; skipping creation"
      write_release_summary "$repo" "$tag" "skipped (release already exists)" "$pkg_version"
      exit 0
    fi
    die "gh release create $tag failed: $create_out"
  fi

  echo "Created release $tag: $create_out"
  write_release_summary "$repo" "$tag" "created" "$pkg_version"
}

main "$@"
