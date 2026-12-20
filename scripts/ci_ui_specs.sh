#!/usr/bin/env bash
set -euo pipefail
log="$RUNNER_TEMP/$1.log"
make "$@" SHARDS=shards CRYSTAL=crystal 2>&1 | tee "$log"
if ! grep -E '^[1-9][0-9]* examples?,' "$log" >> "$GITHUB_STEP_SUMMARY"; then
  echo "No examples reported by $1" >&2
  exit 1
fi
