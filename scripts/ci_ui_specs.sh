#!/usr/bin/env bash
set -euo pipefail
target=${1:-}
if [[ -z "$target" ]]; then
  echo "Missing make target" >&2
  exit 1
fi
log="$RUNNER_TEMP/$target.log"
make "$@" SHARDS=shards CRYSTAL=crystal 2>&1 | tee "$log" || {
  status=$?
  echo "$target failed with exit status $status" >&2
  exit "$status"
}
if ! grep -E '^[1-9][0-9]* examples?,' "$log" >> "$GITHUB_STEP_SUMMARY"; then
  echo "No examples reported by $target" >&2
  exit 1
fi
