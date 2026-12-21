#!/usr/bin/env bash
# Shared conventional PR-title parser for the release automation.
# Valid title: <type>[!]: [@<user> ]<summary>   (repo convention: @<user> <summary>)
# Rule table (highest bump wins):
#   <type>! in title or BREAKING CHANGE in body -> major
#   feat                                        -> minor
#   fix|perf|refactor|revert|chore|docs|ci|test|style|build -> patch
# Usage:
#   pr-title.sh validate <title> [<body>]   exit 0 valid / 1 invalid
#   pr-title.sh bump <title> [<body>]       print major|minor|patch
#   pr-title.sh type <title>                print <type>
# Or source this file and call pr_title_parse / pr_title_bump / pr_title_reason.
set -euo pipefail

PR_TITLE_TYPES='feat|fix|perf|refactor|revert|chore|docs|ci|test|style|build'
PR_TITLE_RE="^(${PR_TITLE_TYPES})(!)?:[[:blank:]]+(.+)\$"

# pr_trim <string>: sets _PR_TRIMMED to the string without surrounding whitespace.
pr_trim() {
  local s="${1-}"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  _PR_TRIMMED="$s"
}

# pr_title_parse <title>
# Sets PR_TYPE and PR_BREAKING (true|false); returns 1 when the title is invalid.
# The optional "@<user> " prefix is the repo convention; titles without it are
# still valid conventional titles (e.g. older PRs) as long as a summary follows.
pr_title_parse() {
  local desc
  PR_TYPE=""
  PR_BREAKING="false"
  pr_trim "${1-}"
  [[ "$_PR_TRIMMED" =~ $PR_TITLE_RE ]] || return 1
  PR_TYPE="${BASH_REMATCH[1]}"
  [[ "${BASH_REMATCH[2]}" == "!" ]] && PR_BREAKING="true"
  pr_trim "${BASH_REMATCH[3]}"
  desc="$_PR_TRIMMED"
  if [[ "$desc" =~ ^@[A-Za-z0-9][A-Za-z0-9_-]*[[:blank:]]+(.*)$ ]]; then
    pr_trim "${BASH_REMATCH[1]}"
    desc="$_PR_TRIMMED"
  elif [[ "$desc" =~ ^@[A-Za-z0-9][A-Za-z0-9_-]*$ ]]; then
    return 1
  fi
  [[ -n "$desc" ]]
}

# pr_title_body_breaking <body>: returns 0 when the body declares a breaking change.
pr_title_body_breaking() {
  local body="${1-}"
  [[ "$body" =~ BREAKING([[:space:]]|-)CHANGE ]]
}

# pr_title_bump <title> [<body>]: prints major|minor|patch; returns 1 if the title is invalid.
pr_title_bump() {
  local title="${1-}" body="${2-}"
  pr_title_parse "$title" || return 1
  if [[ "$PR_BREAKING" == "true" ]] || pr_title_body_breaking "$body"; then
    echo major
  elif [[ "$PR_TYPE" == "feat" ]]; then
    echo minor
  else
    echo patch
  fi
}

# pr_title_reason <title> [<body>]: prints the human-readable reason for the bump.
pr_title_reason() {
  local title="${1-}" body="${2-}"
  pr_title_parse "$title" || return 1
  if [[ "$PR_BREAKING" == "true" ]]; then
    echo "breaking change (! in title)"
  elif pr_title_body_breaking "$body"; then
    echo "breaking change (BREAKING CHANGE in body)"
  elif [[ "$PR_TYPE" == "feat" ]]; then
    echo "feat"
  else
    echo "$PR_TYPE"
  fi
}

usage() {
  sed -n '2,13p' "$0"
}

main() {
  local cmd="${1-}"
  shift || true
  case "$cmd" in
    validate)
      [ $# -ge 1 ] || { usage >&2; exit 2; }
      if pr_title_parse "$1"; then
        printf 'valid: type=%s breaking=%s bump=%s\n' "$PR_TYPE" "$PR_BREAKING" "$(pr_title_bump "$1" "${2-}")"
      else
        printf 'invalid PR title: %q\n' "$1" >&2
        printf 'expected: <type>[!]: @<user> <summary> where <type> is one of: %s\n' "${PR_TITLE_TYPES//|/, }" >&2
        printf '(@<user> is the repo convention; a summary is always required)\n' >&2
        exit 1
      fi
      ;;
    bump)
      [ $# -ge 1 ] || { usage >&2; exit 2; }
      pr_title_bump "$1" "${2-}" || { printf 'invalid PR title: %q\n' "$1" >&2; exit 1; }
      ;;
    type)
      [ $# -ge 1 ] || { usage >&2; exit 2; }
      pr_title_parse "$1" || { printf 'invalid PR title: %q\n' "$1" >&2; exit 1; }
      echo "$PR_TYPE"
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
