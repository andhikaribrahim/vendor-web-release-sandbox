#!/usr/bin/env bash
# Tests for next-version.sh with a stubbed `gh` (fixtures of merged PRs).
# Run: bash .github/scripts/release/next-version.test.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fx="$work/fixtures"
stub="$work/bin"
mkdir -p "$fx" "$stub"

# Stub gh: serve fixtures/<base-branch>.json for `gh pr list --base <branch>`.
cat > "$stub/gh" <<'STUB'
#!/usr/bin/env bash
base=""
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  if [ "${args[$i]}" = "--base" ] && [ $((i + 1)) -lt ${#args[@]} ]; then
    base="${args[$((i + 1))]}"
  fi
done
file="$GH_FIXTURE_DIR/${base//\//__}.json"
if [ -n "$base" ] && [ -f "$file" ]; then
  cat "$file"
else
  echo '[]'
fi
STUB
chmod +x "$stub/gh"

pass=0
fail=0
OUT=""
RC=0

run_next() { # <args...>
  set +e
  OUT=$(PATH="$stub:$PATH" GH_FIXTURE_DIR="$fx" bash "$here/next-version.sh" "$@" 2>&1)
  RC=$?
  set -e
}

ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s\n--- output (rc=%s) ---\n%s\n---\n' "$1" "$RC" "$OUT"; }

expect_version() { # <expected> <description>
  if [ "$RC" -eq 0 ] && printf '%s\n' "$OUT" | grep -qx "next-version: $1"; then
    ok "$2 -> $1"
  else
    bad "$2 expected next-version: $1"
  fi
}

expect_contains() { # <text> <description>
  if printf '%s\n' "$OUT" | grep -qF -- "$1"; then
    ok "$2 contains: $1"
  else
    bad "$2 missing: $1"
  fi
}

# --- Fixtures -----------------------------------------------------------------

# release-v1.7.32: only fix/chore PRs.
cat > "$fx/release-v1.7.32.json" <<'JSON'
[
  {"number": 101, "title": "fix: @alice fix crash", "body": "fixes things", "headRefName": "fix-a", "baseRefName": "release-v1.7.32", "url": "https://example.test/101"},
  {"number": 102, "title": "chore: @alice bump deps", "body": "", "headRefName": "chore-b", "baseRefName": "release-v1.7.32", "url": "https://example.test/102"}
]
JSON

# release-v1.8.0: a fix plus a feat.
cat > "$fx/release-v1.8.0.json" <<'JSON'
[
  {"number": 201, "title": "fix: @alice fix crash", "body": "", "headRefName": "fix-a", "baseRefName": "release-v1.8.0", "url": "https://example.test/201"},
  {"number": 202, "title": "feat: @alice add filter", "body": "", "headRefName": "feat-b", "baseRefName": "release-v1.8.0", "url": "https://example.test/202"}
]
JSON

# release-v2.0.0: feat! in title.
cat > "$fx/release-v2.0.0.json" <<'JSON'
[
  {"number": 301, "title": "feat!: @alice drop legacy API", "body": "", "headRefName": "feat-bang", "baseRefName": "release-v2.0.0", "url": "https://example.test/301"}
]
JSON

# release-v2.0.1: BREAKING CHANGE in body of a fix.
cat > "$fx/release-v2.0.1.json" <<'JSON'
[
  {"number": 302, "title": "fix: @alice change response shape", "body": "Some context\n\nBREAKING CHANGE: response now returns items[]", "headRefName": "fix-breaking", "baseRefName": "release-v2.0.1", "url": "https://example.test/302"}
]
JSON

# release-v1.9.0: PR merging a feature branch (chore title) whose sub-PR is a feat,
# and a sub-PR nested one level deeper (fix!).
cat > "$fx/release-v1.9.0.json" <<'JSON'
[
  {"number": 400, "title": "chore: @alice merge feature branch", "body": "", "headRefName": "ads-product-recommendation", "baseRefName": "release-v1.9.0", "url": "https://example.test/400"}
]
JSON
cat > "$fx/ads-product-recommendation.json" <<'JSON'
[
  {"number": 401, "title": "chore: @alice merge inner branch", "body": "", "headRefName": "wp-401-inner", "baseRefName": "ads-product-recommendation", "url": "https://example.test/401"}
]
JSON
cat > "$fx/wp-401-inner.json" <<'JSON'
[
  {"number": 402, "title": "feat: @alice add recommendation strip", "body": "", "headRefName": "wp-402-leaf", "baseRefName": "wp-401-inner", "url": "https://example.test/402"}
]
JSON

# release-v1.9.1: sub-PR breaking change in a feature branch.
cat > "$fx/release-v1.9.1.json" <<'JSON'
[
  {"number": 410, "title": "fix: @alice merge feature", "body": "", "headRefName": "feat-x", "baseRefName": "release-v1.9.1", "url": "https://example.test/410"}
]
JSON
cat > "$fx/feat-x.json" <<'JSON'
[
  {"number": 411, "title": "fix: @alice sub fix", "body": "BREAKING CHANGE: contract changed", "headRefName": "wp-411", "baseRefName": "feat-x", "url": "https://example.test/411"}
]
JSON

# release-empty: no merged PRs.
cat > "$fx/release-empty.json" <<'JSON'
[]
JSON

# release-invalid: a PR without a valid type.
cat > "$fx/release-invalid.json" <<'JSON'
[
  {"number": 501, "title": "update readme", "body": "", "headRefName": "misc", "baseRefName": "release-invalid", "url": "https://example.test/501"}
]
JSON

# Cycle: branch-a has a PR from branch-b and vice versa.
cat > "$fx/branch-a.json" <<'JSON'
[
  {"number": 601, "title": "fix: @alice a", "body": "", "headRefName": "branch-b", "baseRefName": "branch-a", "url": "https://example.test/601"}
]
JSON
cat > "$fx/branch-b.json" <<'JSON'
[
  {"number": 602, "title": "chore: @alice b", "body": "", "headRefName": "branch-a", "baseRefName": "branch-b", "url": "https://example.test/602"}
]
JSON

# Overlap: two branches share PR #701.
cat > "$fx/branch-one.json" <<'JSON'
[
  {"number": 701, "title": "fix: @alice shared", "body": "", "headRefName": "shared-head", "baseRefName": "branch-one", "url": "https://example.test/701"}
]
JSON
cat > "$fx/branch-two.json" <<'JSON'
[
  {"number": 701, "title": "fix: @alice shared", "body": "", "headRefName": "shared-head", "baseRefName": "branch-two", "url": "https://example.test/701"},
  {"number": 702, "title": "feat: @alice only two", "body": "", "headRefName": "two-head", "baseRefName": "branch-two", "url": "https://example.test/702"}
]
JSON

# --- Cases --------------------------------------------------------------------

# AC1: only fix/chore -> patch, output names the PRs.
run_next 1.7.31 release-v1.7.32 -R test/repo
expect_version 1.7.32 'only fix/chore PRs from 1.7.31'
expect_contains '#101' 'names PR #101'
expect_contains '#102' 'names PR #102'

# AC1: any feat -> minor.
run_next 1.7.31 release-v1.8.0 -R test/repo
expect_version 1.8.0 'feat present from 1.7.31'
expect_contains '#202 minor (feat)' 'names feat PR #202 with reason'

# AC1: ! in title -> major.
run_next 1.7.31 release-v2.0.0 -R test/repo
expect_version 2.0.0 'breaking ! in title from 1.7.31'
expect_contains 'breaking change (! in title)' 'reason names breaking title'

# AC1: BREAKING CHANGE in body -> major.
run_next 1.7.31 release-v2.0.1 -R test/repo
expect_version 2.0.0 'BREAKING CHANGE in body from 1.7.31'
expect_contains 'breaking change (BREAKING CHANGE in body)' 'reason names breaking body'

# AC2: sub-PRs merged into feature branches are counted (two levels deep).
run_next 1.7.31 release-v1.9.0 -R test/repo
expect_version 1.8.0 'sub-PR feat counted through feature branches'
expect_contains '#402 minor (feat)' 'names nested sub-PR #402'
expect_contains '#400 patch (chore)' 'names top-level PR #400'

# AC2: breaking change in a sub-PR.
run_next 1.7.31 release-v1.9.1 -R test/repo
expect_version 2.0.0 'breaking change in sub-PR counted'
expect_contains '#411 major' 'names sub-PR #411'

# At least a patch when there are no PRs.
run_next 1.7.31 release-empty -R test/repo
expect_version 1.7.32 'no PRs still bumps patch'

# Invalid PR title fails loudly.
run_next 1.7.31 release-invalid -R test/repo
if [ "$RC" -ne 0 ] && printf '%s\n' "$OUT" | grep -q 'invalid title'; then
  ok 'invalid PR title exits non-zero and names PR #501'
else
  bad 'invalid PR title should fail'
fi

# Cycle in branch recursion terminates.
run_next 1.7.31 branch-a -R test/repo
expect_version 1.7.32 'branch cycle terminates and counts both PRs'
expect_contains '#601' 'names #601'
expect_contains '#602' 'names #602'

# Multiple branches are combined and deduplicated.
run_next 1.7.31 branch-one branch-two -R test/repo
expect_version 1.8.0 'multiple branches combined'
if [ "$(printf '%s\n' "$OUT" | grep -c '#701')" -eq 1 ]; then
  ok 'shared PR #701 counted once'
else
  bad 'shared PR #701 should be counted once'
fi

# v-prefixed base version is accepted.
run_next v1.7.31 release-v1.7.32 -R test/repo
expect_version 1.7.32 'v-prefixed base version accepted'

printf '\nnext-version tests: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
