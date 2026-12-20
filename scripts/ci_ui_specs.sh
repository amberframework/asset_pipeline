#!/usr/bin/env bash
set -euo pipefail
log="$RUNNER_TEMP/$1.log"
make "$@" SHARDS=shards CRYSTAL=crystal 2>&1 | tee "$log" || {
  status=$?
  echo "$1 failed with exit status $status" >&2
  exit "$status"
}
if ! grep -E '^[1-9][0-9]* examples?,' "$log" >> "$GITHUB_STEP_SUMMARY"; then
  echo "No examples reported by $1" >&2
  exit 1
fi
