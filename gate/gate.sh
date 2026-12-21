#!/usr/bin/env bash
# The ci-ok gate. Never fails: on any doubt it outputs skip=false, and CI runs.
set -uo pipefail

decide() {
  echo "skip=$1" >>"$GITHUB_OUTPUT"
  echo "reason=$2" >>"$GITHUB_OUTPUT"
  echo "ci-ok gate: skip=$1 ($2)"
  echo "ci-ok gate on \`${CI_OK_SHA:0:7}\`: skip=$1 ($2)" >>"$GITHUB_STEP_SUMMARY"
  exit 0
}

# A manual run is a request to run CI. The default branch's pushes are where a merge gets verified.
if [ "$CI_OK_EVENT" = workflow_dispatch ]; then
  decide false "manual run"
fi
if [ "$CI_OK_EVENT" = push ] && [ -n "$CI_OK_DEFAULT_BRANCH" ] && [ "$CI_OK_REF_NAME" = "$CI_OK_DEFAULT_BRANCH" ]; then
  decide false "push to $CI_OK_DEFAULT_BRANCH"
fi

# The combined status holds the newest status of each context. Tab-separated: state, minutes since the last update,
# description.
if ! line=$(gh api "repos/$GITHUB_REPOSITORY/commits/$CI_OK_SHA/status" --jq "
  .statuses[] | select(.context == \"$CI_OK_CONTEXT\")
  | [.state, ((now - (.updated_at | fromdateiso8601)) / 60 | floor), (.description // \"\")] | @tsv" 2>&1); then
  echo "::warning title=ci-ok gate::could not read the commit status, so CI runs: $line"
  decide false "status not readable"
fi

if [ -z "$line" ]; then
  decide false "no $CI_OK_CONTEXT status"
fi
IFS=$'\t' read -r state age description <<<"$line"

case "$state" in
  success)
    decide true "$CI_OK_CONTEXT is already success: $description"
    ;;
  pending)
    if [[ "$description" == "local run"* ]] && [ "$age" -lt "$CI_OK_STALE_MINUTES" ]; then
      decide true "a local run is in progress (last heartbeat ${age} min ago): $description"
    fi
    decide false "stale pending $CI_OK_CONTEXT (${age} min old): $description"
    ;;
  *)
    decide false "$CI_OK_CONTEXT is $state: $description"
    ;;
esac
