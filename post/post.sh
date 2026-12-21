#!/usr/bin/env bash
# Posts ci-ok = success. Never posts failure.
set -uo pipefail

if [ -n "$CI_OK_NEEDS" ]; then
  # A need with an output whose name starts with `skip` is the gate: it does not count as work done. It skipped this
  # check when its `skip` (one check) or `skip-<check>` (named checks) is "true".
  verdict=$(jq -r --arg check "${CI_OK_CHECK:-}" '
    def is_gate: ((.outputs // {}) | keys | any(startswith("skip")));
    def skipped: (.outputs // {}) as $o
      | ($o.skip == "true") or ($check != "" and $o["skip-" + $check] == "true");
    if any(.[]; skipped) then "the gate skipped the CI jobs"
    elif any(.[]; .result == "failure" or .result == "cancelled") then "a job failed or was cancelled"
    elif any(.[] | select(is_gate | not); .result == "success") then "ok"
    else "no CI job ran" end' <<<"$CI_OK_NEEDS") || {
    echo "::error title=ci-ok post::the needs input is not JSON; pass \${{ toJSON(needs) }}"
    exit 1
  }
  if [ "$verdict" != ok ]; then
    echo "ci-ok post: not posting: $verdict."
    exit 0
  fi
fi

if [ "$CI_OK_HEAD_REPO" != "$GITHUB_REPOSITORY" ]; then
  echo "::warning title=ci-ok post::a pull request from a fork has a read-only token. A maintainer signs it off with \`gh pr checkout <n> && gh ci-ok\`."
  exit 0
fi

run_url="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
if out=$(gh api -X POST "repos/$GITHUB_REPOSITORY/statuses/$CI_OK_SHA" \
  -f state=success -f context="$CI_OK_CONTEXT" -f description="$CI_OK_DESCRIPTION" -f target_url="$run_url" 2>&1); then
  echo "ci-ok post: $CI_OK_CONTEXT = success on $CI_OK_SHA"
  echo "\`$CI_OK_CONTEXT\` = success on \`${CI_OK_SHA:0:7}\`" >>"$GITHUB_STEP_SUMMARY"
  exit 0
fi

# Dependabot's pull requests and other read-only tokens: warn. A missing `statuses: write` in a normal run is a setup
# mistake and fails, so nobody waits for a ci-ok that never comes.
if [[ "$out" == *"Resource not accessible by integration"* ]] && [ "${GITHUB_ACTOR:-}" = "dependabot[bot]" ]; then
  echo "::warning title=ci-ok post::read-only token, ci-ok not posted: $out"
  exit 0
fi
echo "::error title=ci-ok post::could not post $CI_OK_CONTEXT (does the job have permissions: statuses: write?): $out"
exit 1
