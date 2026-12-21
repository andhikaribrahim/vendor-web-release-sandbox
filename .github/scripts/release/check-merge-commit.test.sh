#!/usr/bin/env bash
# Unit tests for check-merge-commit.sh using a fake `gh` on PATH.
# Usage: check-merge-commit.test.sh
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
sut="$script_dir/check-merge-commit.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Fake gh backed by fixture files in $FAKE_GH_DIR.
set -euo pipefail
cmd="$1"
shift
case "$cmd" in
  repo)
    echo "acme/widgets"
    ;;
  pr)
    # gh pr view <n> -R <repo> --json ... -q ...
    n="$2"
    fixture="$FAKE_GH_DIR/pr-$n"
    [ -f "$fixture" ] || { echo "fake gh: unknown PR $n" >&2; exit 1; }
    cat "$fixture"
    ;;
  api)
    endpoint="$1"
    sha="${endpoint##*/commits/}"
    fixture="$FAKE_GH_DIR/commit-$sha"
    [ -f "$fixture" ] || { echo "fake gh: unknown commit $sha" >&2; exit 1; }
    cat "$fixture"
    ;;
  *)
    echo "fake gh: unsupported command $cmd" >&2
    exit 1
    ;;
esac
EOF
chmod +x "$tmp/bin/gh"

export PATH="$tmp/bin:$PATH"
export FAKE_GH_DIR="$tmp/fixtures"
mkdir -p "$FAKE_GH_DIR"

# Fixtures: TSV state, mergeCommit.oid (or -), base, head
printf 'MERGED\tmerge12345678\trelease-v1.0.0\tfeat/merge\n' > "$FAKE_GH_DIR/pr-1"
printf '2\n' > "$FAKE_GH_DIR/commit-merge12345678"
printf 'MERGED\tsquash2222222\trelease-v1.0.0\tfeat/squash\n' > "$FAKE_GH_DIR/pr-2"
printf '1\n' > "$FAKE_GH_DIR/commit-squash2222222"
printf 'MERGED\t-\trelease-v1.0.0\tfeat/rebase\n' > "$FAKE_GH_DIR/pr-3"
printf 'OPEN\t-\trelease-v1.0.0\tfeat/open\n' > "$FAKE_GH_DIR/pr-4"

pass=0
fail=0

run_case() {
  local name="$1" expected_rc="$2" expected_text="$3"
  shift 3
  local out rc=0
  out=$(bash "$sut" "$@" 2>&1) || rc=$?
  if [ "$rc" -ne "$expected_rc" ]; then
    echo "FAIL: $name (exit $rc, expected $expected_rc)"
    printf '    %s\n' "${out//$'\n'/$'\n'    }"
    fail=$((fail + 1))
    return
  fi
  if ! printf '%s\n' "$out" | grep -Fq "$expected_text"; then
    echo "FAIL: $name (output missing: $expected_text)"
    printf '    %s\n' "${out//$'\n'/$'\n'    }"
    fail=$((fail + 1))
    return
  fi
  echo "PASS: $name"
  pass=$((pass + 1))
}

run_case "merge commit passes" 0 "OK merge commit merge123 (2 parents)" 1 -R acme/widgets
run_case "squash merge fails" 1 "NOT A MERGE COMMIT squash22 (1 parent)" 2 -R acme/widgets
run_case "rebase merge (no merge commit) fails" 1 "NOT A MERGE COMMIT (no merge commit recorded)" 3 -R acme/widgets
run_case "open PR is not accepted" 1 "OPEN (not merged yet)" 4 -R acme/widgets
run_case "mixed PRs fail" 1 "NOT A MERGE COMMIT" 1 2 -R acme/widgets
run_case "no args is usage error" 2 "usage:"
run_case "-R without value is usage error" 2 "usage:" 1 -R

# Default repo resolution when -R is omitted (fake gh repo view -> acme/widgets).
run_case "repo defaults to gh repo view" 0 "OK merge commit" 1

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
