#!/usr/bin/env bash
# Capture a separate Mac performance before the simulator boots. Keep this
# take apart from the simultaneous recording and its synchronization report.
set -euo pipefail
mac=$1
out=$2
dir=$(mktemp -d "$RUNNER_TEMP/take.XXXXXX")
PET_FILM="$dir" "$mac" &
pid=$!
trap 'if [[ -n "$pid" ]];then kill "$pid" 2>/dev/null || true;fi' EXIT
for ((i=0;i<45;i++));do
  [[ -f "$dir/ready" ]] && break
  kill -0 "$pid"
  sleep 1
done
test -f "$dir/ready"
ruby -e 'puts Time.now.to_f+3' > "$dir/start.tmp"
mv "$dir/start.tmp" "$dir/start"
for ((i=0;i<125;i++));do
  [[ -f "$dir/done" ]] && break
  kill -0 "$pid" 2>/dev/null || break
  sleep 1
done
grep -qx ok "$dir/done" || { echo "Mac recording failed or timed out in $dir" >&2; exit 1; }
if [[ ${PET_PROFILE:-} == 1 ]]; then
  for f in "$dir"/mac*.csv; do cp "$f" "$out/profile-${f##*/}"; done
else
  for f in "$dir"/mac*.{csv,mp4}; do cp "$f" "$out/solo-${f##*/}"; done
fi
wait "$pid"
pid=
rm -rf "$dir"
