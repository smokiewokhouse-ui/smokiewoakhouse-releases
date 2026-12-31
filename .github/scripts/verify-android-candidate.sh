#!/usr/bin/env bash
set -euo pipefail

fail() { printf '::error::%s\n' "$1"; exit 1; }

source_repository=smokiewokhouse-ui/smokiewoakhouse
[[ "${RUN_ID:-}" =~ ^[0-9]+$ ]] || fail 'Enter a numeric source workflow run ID'
test -n "${GH_TOKEN:-}" || fail 'SOURCE_ACTIONS_READ_TOKEN is missing from production'

run=$(gh api "repos/$source_repository/actions/runs/$RUN_ID") ||
  fail 'The token cannot read this private Actions run. Check its repository selection, expiration, and Actions read permission.'
jq -e --arg repo "$source_repository" '
  .path == ".github/workflows/android.yml" and .conclusion == "success"
  and .head_branch == "main" and .head_repository.full_name == $repo
  and (.event == "push" or .event == "workflow_dispatch")' <<< "$run" >/dev/null ||
  fail 'The run is not a successful Android build from the private main branch'
source_commit=$(jq -er .head_sha <<< "$run")

candidate="$RUNNER_TEMP/android-candidate"
gh run download "$RUN_ID" --repo "$source_repository" --name signed-production-candidate --dir "$candidate" ||
  fail 'Could not download the signed candidate. Check that the source artifact is still available.'
digest=$(sha256sum "$candidate/app.apk" | cut -d ' ' -f1)
jq -e --arg sha "$source_commit" --arg digest "$digest" '
  .sourceCommit == $sha and .sha256 == $digest and .apk == "app.apk"
  and .channel == "production" and .packageId == "com.example.smokiewoakhouse"
  and (.versionCode | type == "number")' "$candidate/update.json" >/dev/null ||
  fail 'APK checksum or candidate metadata did not match the source run'
printf 'Verified private candidate for run %s, commit %s, SHA-256 %s\n' "$RUN_ID" "$source_commit" "$digest"
