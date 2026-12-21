#!/usr/bin/env bash
set -euo pipefail

repo=${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is not set}
run_id=${GITHUB_RUN_ID:?GITHUB_RUN_ID is not set}
branch=${STATUS_BRANCH:-ci-status}
self=${STATUS_SELF:-Report}
file=${STATUS_FILE:-ci-status.md}
tail_lines=${STATUS_TAIL_LINES:-200}
ok_tail_lines=${STATUS_OK_TAIL_LINES:-15}
remote=${STATUS_REMOTE:-https://x-access-token:${GH_TOKEN:?GH_TOKEN is not set}@github.com/${repo}.git}
author_name=${STATUS_AUTHOR_NAME:-github-actions[bot]}
author_email=${STATUS_AUTHOR_EMAIL:-41898282+github-actions[bot]@users.noreply.github.com}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
report="$work/$file"
clone="$work/clone"

jobs_json=$(gh api "repos/$repo/actions/runs/$run_id/jobs?per_page=100")

job_log() {
  local logs
  logs=$(gh api --allow-escape-sequences "repos/$repo/actions/jobs/$1/logs" 2>&1 || true)
  printf '%s\n' "$logs" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/\r$//; s/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z //' | tail -n "$2"
}

job_errors() {
  local logs
  logs=$(gh api --allow-escape-sequences "repos/$repo/actions/jobs/$1/logs" 2>&1 || true)
  printf '%s\n' "$logs" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/\r$//; s/^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z //' | { grep -E '^e: |^error: |Execution failed for task' || true; } | awk '!seen[$0]++' | head -n 60
}

{
  echo "# CI status"
  echo
  echo "- workflow: ${GITHUB_WORKFLOW:-unknown}"
  echo "- run: $run_id"
  echo "- branch: ${GITHUB_REF_NAME:-unknown}"
  echo "- commit: ${GITHUB_SHA:-unknown}"
  echo "- event: ${GITHUB_EVENT_NAME:-unknown}"
  echo "- written: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  echo "| job | result |"
  echo "| --- | --- |"
  jq -r --arg self "$self" '.jobs[] | select(.name != $self) | "| \(.name) | \(.conclusion // .status) |"' <<<"$jobs_json"

  while IFS=$'\t' read -r id name; do
    [ -n "$id" ] || continue
    echo
    echo "## $name"
    echo
    jq -r --argjson id "$id" '.jobs[] | select(.id == $id) | .steps[] | select(.conclusion == "failure") | "- failed step: \(.name)"' <<<"$jobs_json"
    echo
    echo '```'
    job_log "$id" "$tail_lines"
    echo '```'
    echo
    echo "### Compiler errors"
    echo
    echo '```'
    job_errors "$id"
    echo '```'
  done < <(jq -r --arg self "$self" '.jobs[] | select(.name != $self and .conclusion == "failure") | "\(.id)\t\(.name)"' <<<"$jobs_json")

  echo
  echo "## Last lines of the other jobs"
  while IFS=$'\t' read -r id name result; do
    [ -n "$id" ] || continue
    echo
    echo "<details><summary>$name ($result)</summary>"
    echo
    echo '```'
    job_log "$id" "$ok_tail_lines"
    echo '```'
    echo
    echo "</details>"
  done < <(jq -r --arg self "$self" '.jobs[] | select(.name != $self and .conclusion != "failure") | "\(.id)\t\(.name)\t\(.conclusion // .status)"' <<<"$jobs_json")
} > "$report"

prepare_clone() {
  rm -rf "$clone"
  if git ls-remote --exit-code --heads "$remote" "$branch" >/dev/null 2>&1; then
    git clone --quiet --depth 1 --branch "$branch" "$remote" "$clone"
  else
    git init --quiet -b "$branch" "$clone"
    git -C "$clone" remote add origin "$remote"
  fi
}

commit_report() {
  cp "$report" "$clone/$file"
  git -C "$clone" add "$file"
  if git -C "$clone" diff --cached --quiet; then
    return 1
  fi
  git -C "$clone" -c user.name="$author_name" -c user.email="$author_email" \
    commit --quiet -m "ci: ${GITHUB_WORKFLOW:-status} run $run_id on ${GITHUB_REF_NAME:-unknown} [skip ci]"
}

for attempt in 1 2 3; do
  prepare_clone
  commit_report || { echo "nothing to commit"; exit 0; }
  if git -C "$clone" push --quiet origin "HEAD:refs/heads/$branch"; then
    echo "status written to $branch"
    exit 0
  fi
  echo "push failed (attempt $attempt)" >&2
  sleep $((attempt * 3))
done

echo "could not write the status" >&2
exit 1
