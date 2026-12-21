#!/usr/bin/env bash
# Unit tests for publish-github-release.sh using a fake gh CLI.
# Usage: publish-github-release.test.sh
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SCRIPT="$SCRIPT_DIR/../publish-github-release.sh"

pass=0
fail=0

ok() { pass=$((pass + 1)); echo "ok - $1"; }
not_ok() { fail=$((fail + 1)); echo "not ok - $1"; [ -z "${2:-}" ] || echo "  $2"; }

# Build an isolated fixture: temp dir with fake gh, a package.json and a summary file.
setup() {
  TMP=$(mktemp -d)
  mkdir -p "$TMP/bin" "$TMP/repo"
  export FAKE_GH_LOG="$TMP/gh.log"
  export FAKE_STATE_FILE="$TMP/state"
  export FAKE_REPO="andhikaribrahim/vendor-web-release-sandbox"
  export FAKE_LATEST="true"
  export FAKE_CREATE_FAIL=""
  export FAKE_CONCURRENT=""
  export FAKE_API_ERROR=""
  : > "$FAKE_GH_LOG"
  rm -f "$FAKE_STATE_FILE"
  cat > "$TMP/bin/gh" <<'FAKE'
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$FAKE_GH_LOG"
case "${1:-}" in
  repo)
    echo "$FAKE_REPO"
    ;;
  api)
    if [ -n "$FAKE_API_ERROR" ]; then
      echo "gh: Internal Server Error (HTTP 500)" >&2
      exit 1
    fi
    case "${2:-}" in
      */releases/latest)
        if [ -f "$FAKE_STATE_FILE" ]; then
          if [ "$FAKE_LATEST" = "true" ]; then cat "$FAKE_STATE_FILE"; else echo "v9.9.9"; fi
          exit 0
        fi
        echo "gh: Not Found (HTTP 404)" >&2
        exit 1
        ;;
      */releases/tags/*)
        want="${2##*/tags/}"
        if [ -f "$FAKE_STATE_FILE" ] && [ "$(cat "$FAKE_STATE_FILE")" = "$want" ]; then
          echo "$want"
          exit 0
        fi
        echo "gh: Not Found (HTTP 404)" >&2
        exit 1
        ;;
      *)
        echo "unexpected gh api call: $*" >&2
        exit 1
        ;;
    esac
    ;;
  release)
    case "${2:-}" in
      create)
        if [ -n "$FAKE_CREATE_FAIL" ]; then
          echo "gh: release create failed" >&2
          exit 1
        fi
        if [ -n "$FAKE_CONCURRENT" ]; then
          echo "$3" > "$FAKE_STATE_FILE"
          echo "gh: Validation Failed (HTTP 422)" >&2
          exit 1
        fi
        echo "$3" > "$FAKE_STATE_FILE"
        echo "https://github.com/$FAKE_REPO/releases/tag/$3"
        ;;
      view)
        if [ ! -f "$FAKE_STATE_FILE" ]; then
          echo "gh: Not Found (HTTP 404)" >&2
          exit 1
        fi
        tag="$3"
        cat <<JSON
{"tagName":"$tag","name":"$tag","isDraft":false,"isPrerelease":false,"targetCommitish":"production","publishedAt":"2026-12-21T00:00:00Z","url":"https://github.com/$FAKE_REPO/releases/tag/$tag","body":"## What's Changed\\n* test change"}
JSON
        ;;
      *)
        echo "unexpected gh release call: $*" >&2
        exit 1
        ;;
    esac
    ;;
  *)
    echo "unexpected gh call: $*" >&2
    exit 1
    ;;
esac
FAKE
  chmod +x "$TMP/bin/gh"
  export GITHUB_STEP_SUMMARY="$TMP/summary.md"
  : > "$GITHUB_STEP_SUMMARY"
  export GITHUB_REPOSITORY="$FAKE_REPO"
  export PATH="$TMP/bin:$PATH"
}

teardown() { rm -rf "$TMP"; }

run_script() {
  set +e
  OUT=$(cd "$TMP/repo" && "$SCRIPT" "$@" 2>"$TMP/stderr")
  RC=$?
  set -e
  ERR=$(cat "$TMP/stderr")
  SUM=$(cat "$GITHUB_STEP_SUMMARY")
}

# 1. Happy path: merged release-v0.0.1 with matching package.json creates the release.
setup
printf '{\n  "name": "x",\n  "version": "0.0.1"\n}\n' > "$TMP/repo/package.json"
run_script release-v0.0.1
if [ "$RC" -eq 0 ] \
  && grep -qF 'release create v0.0.1 --repo andhikaribrahim/vendor-web-release-sandbox --target production --title v0.0.1 --generate-notes --latest' "$FAKE_GH_LOG" \
  && grep -qF -- '- Result: created' <<<"$SUM" \
  && grep -qF -- "- Latest: \`true\`" <<<"$SUM" \
  && grep -qF -- '- URL: https://github.com/andhikaribrahim/vendor-web-release-sandbox/releases/tag/v0.0.1' <<<"$SUM" \
  && grep -qF -- "- package.json version on production: \`0.0.1\`" <<<"$SUM" \
  && grep -qF "* test change" <<<"$SUM"; then
  ok "happy path creates release with expected flags and read-back summary"
else
  not_ok "happy path creates release with expected flags and read-back summary" "rc=$RC err=$ERR sum=$SUM"
fi
teardown

# 2. Version mismatch stops the job and never calls release create.
setup
printf '{\n  "name": "x",\n  "version": "1.7.32"\n}\n' > "$TMP/repo/package.json"
run_script release-v0.0.2
if [ "$RC" -ne 0 ] \
  && grep -qF "version mismatch: branch release-v0.0.2 expects 0.0.2, but package.json on production is 1.7.32" <<<"$ERR" \
  && ! grep -q 'release create' "$FAKE_GH_LOG" \
  && grep -qF 'Release publish failed' <<<"$SUM"; then
  ok "version mismatch fails clearly without creating a release"
else
  not_ok "version mismatch fails clearly without creating a release" "rc=$RC err=$ERR log=$(cat "$FAKE_GH_LOG")"
fi
teardown

# 3. Re-run when the release already exists: notice, no create, summary written.
setup
printf '{\n  "name": "x",\n  "version": "0.0.1"\n}\n' > "$TMP/repo/package.json"
echo v0.0.1 > "$FAKE_STATE_FILE"
run_script release-v0.0.1
if [ "$RC" -eq 0 ] \
  && grep -qF '::notice::Release v0.0.1 already exists; skipping creation' <<<"$OUT" \
  && ! grep -q 'release create' "$FAKE_GH_LOG" \
  && grep -qF -- '- Result: skipped (release already exists)' <<<"$SUM"; then
  ok "existing release is skipped with a notice and no create call"
else
  not_ok "existing release is skipped with a notice and no create call" "rc=$RC out=$OUT err=$ERR log=$(cat "$FAKE_GH_LOG")"
fi
teardown

# 4. Non-release branch name is rejected before touching gh.
setup
printf '{\n  "name": "x",\n  "version": "1.7.32"\n}\n' > "$TMP/repo/package.json"
run_script feature/foo
if [ "$RC" -ne 0 ] \
  && grep -qF "not a release-v<major>.<minor>.<patch> branch" <<<"$ERR" \
  && [ ! -s "$FAKE_GH_LOG" ]; then
  ok "non-release branch name is rejected without calling gh"
else
  not_ok "non-release branch name is rejected without calling gh" "rc=$RC err=$ERR log=$(cat "$FAKE_GH_LOG")"
fi
teardown

# 5. API error while checking existence is a hard failure, not "release missing".
setup
printf '{\n  "name": "x",\n  "version": "0.0.1"\n}\n' > "$TMP/repo/package.json"
export FAKE_API_ERROR=1
run_script release-v0.0.1
if [ "$RC" -ne 0 ] \
  && grep -qF 'could not check whether release v0.0.1 exists' <<<"$ERR" \
  && ! grep -q 'release create' "$FAKE_GH_LOG"; then
  ok "existence-check API error fails without creating a release"
else
  not_ok "existence-check API error fails without creating a release" "rc=$RC err=$ERR log=$(cat "$FAKE_GH_LOG")"
fi
teardown

# 6. gh release create failure is reported and fails the job.
setup
printf '{\n  "name": "x",\n  "version": "0.0.1"\n}\n' > "$TMP/repo/package.json"
export FAKE_CREATE_FAIL=1
run_script release-v0.0.1
if [ "$RC" -ne 0 ] \
  && grep -qF 'gh release create v0.0.1 failed' <<<"$ERR"; then
  ok "release create failure fails the job with gh output"
else
  not_ok "release create failure fails the job with gh output" "rc=$RC err=$ERR"
fi
teardown

# 7. Concurrent creation: create fails but release now exists -> skip with notice.
setup
printf '{\n  "name": "x",\n  "version": "0.0.1"\n}\n' > "$TMP/repo/package.json"
export FAKE_CONCURRENT=1
run_script release-v0.0.1
if [ "$RC" -eq 0 ] \
  && grep -qF '::notice::Release v0.0.1 already exists; skipping creation' <<<"$OUT" \
  && grep -qF -- '- Result: skipped (release already exists)' <<<"$SUM"; then
  ok "concurrent creation race is treated as skipped"
else
  not_ok "concurrent creation race is treated as skipped" "rc=$RC out=$OUT err=$ERR sum=$SUM"
fi
teardown

# 8. Read-back that is not latest fails the job.
setup
printf '{\n  "name": "x",\n  "version": "0.0.1"\n}\n' > "$TMP/repo/package.json"
export FAKE_LATEST=false
run_script release-v0.0.1
if [ "$RC" -ne 0 ] \
  && grep -qF "latest release is 'v9.9.9', expected 'v0.0.1'" <<<"$ERR"; then
  ok "read-back showing a non-latest release fails the job"
else
  not_ok "read-back showing a non-latest release fails the job" "rc=$RC err=$ERR sum=$SUM"
fi
teardown

echo
echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
