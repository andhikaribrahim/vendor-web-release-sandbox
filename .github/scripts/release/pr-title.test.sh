#!/usr/bin/env bash
# Unit tests for the PR title rule table in pr-title.sh.
# Run: bash .github/scripts/release/pr-title.test.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=SCRIPTDIR/pr-title.sh
source "$here/pr-title.sh"

pass=0
fail=0

expect_bump() { # <expected bump> <title> [<body>]
  local expected="$1" title="$2" body="${3-}" got
  if ! got=$(pr_title_bump "$title" "$body"); then
    got="INVALID"
  fi
  if [ "$got" = "$expected" ]; then
    pass=$((pass + 1))
    printf 'ok   %-7s %s\n' "$got" "$title"
  else
    fail=$((fail + 1))
    printf 'FAIL expected=%s got=%s title=%q body=%q\n' "$expected" "$got" "$title" "$body"
  fi
}

expect_invalid() { # <title>
  local title="$1" got
  if got=$(pr_title_bump "$title"); then
    fail=$((fail + 1))
    printf 'FAIL expected=INVALID got=%s title=%q\n' "$got" "$title"
  else
    pass=$((pass + 1))
    printf 'ok   INVALID %q\n' "$title"
  fi
}

# Rule table: every valid type -> bump.
expect_bump patch 'fix: @alice fix crash on empty list'
expect_bump patch 'chore: @alice bump deps'
expect_bump patch 'perf: @alice speed up table'
expect_bump patch 'refactor: @alice split component'
expect_bump patch 'revert: @alice revert bad change'
expect_bump patch 'docs: @alice document release flow'
expect_bump patch 'ci: @alice add release workflow'
expect_bump patch 'test: @alice cover title parser'
expect_bump patch 'style: @alice format files'
expect_bump patch 'build: @alice tune bundle config'
expect_bump minor 'feat: @alice add new filter'
expect_bump minor 'feat: @alice_v2 add underscore handle'
# Legacy conventional titles without the @user prefix still parse.
expect_bump patch 'fix: fix crash without handle'
expect_bump minor 'feat: add ads recommendation design tokens (WP-6280)'

# Breaking changes: ! in title or BREAKING CHANGE in body -> major.
expect_bump major 'feat!: @alice drop legacy API'
expect_bump major 'fix!: @alice change response shape'
expect_bump major 'chore!: @alice remove runtime'
expect_bump major 'feat: @alice new API' 'BREAKING CHANGE: response now returns items[]'
expect_bump major 'fix: @alice correct field' 'body line
BREAKING CHANGE: old field removed'
expect_bump major 'fix: @alice correct field' 'BREAKING-CHANGE: synonym footer'

# Invalid titles.
expect_invalid 'update readme'
expect_invalid 'Update: @alice capitalize type'
expect_invalid 'feature: @alice not a canonical type'
expect_invalid 'release: @alice release v1.7.32'
expect_invalid 'feat @alice missing colon'
expect_invalid 'feat: @alice'
expect_invalid 'feat: @alice '
expect_invalid 'feat(scope): @alice scope not allowed'
expect_invalid ''

# Rule table fixtures: sets of PR titles from base 1.7.31 -> expected next version.
next_from() { # <base> <title>...
  local base="$1"
  shift
  local bump="patch" rank=1 title b r
  local ma mi pa
  IFS=. read -r ma mi pa <<<"$base"
  for title in "$@"; do
    b=$(pr_title_bump "$title")
    case "$b" in
      major) r=3 ;;
      minor) r=2 ;;
      *) r=1 ;;
    esac
    if [ "$r" -gt "$rank" ]; then
      rank=$r
      bump=$b
    fi
  done
  case "$bump" in
    major) echo "$((ma + 1)).0.0" ;;
    minor) echo "$ma.$((mi + 1)).0" ;;
    patch) echo "$ma.$mi.$((pa + 1))" ;;
  esac
}

expect_next() { # <expected> <base> <title>...
  local expected="$1" base="$2" got
  shift 2
  got=$(next_from "$base" "$@")
  if [ "$got" = "$expected" ]; then
    pass=$((pass + 1))
    printf 'ok   next=%s from %s (%d titles)\n' "$got" "$base" "$#"
  else
    fail=$((fail + 1))
    printf 'FAIL expected=%s got=%s base=%s titles=%s\n' "$expected" "$got" "$base" "$*"
  fi
}

expect_next 1.7.32 1.7.31 'fix: @alice a' 'chore: @alice b'
expect_next 1.7.32 1.7.31 'fix: @alice a' 'docs: @alice b' 'refactor: @alice c'
expect_next 1.8.0 1.7.31 'fix: @alice a' 'feat: @alice b' 'chore: @alice c'
expect_next 2.0.0 1.7.31 'feat: @alice a' 'fix!: @alice b'
expect_next 2.0.0 1.7.31 'feat: @alice a' 'chore: @alice b' 'fix!: @alice c'

printf '\npr-title tests: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
