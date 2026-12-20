#!/usr/bin/env bash
# Run after the checkpoint pass on the dedicated simulator device.
set -euo pipefail
device=$1
mac=$2
out=$3
bundle=org.amberframework.PetTracker
data="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents"
dir=$(mktemp -d "$RUNNER_TEMP/petfilm.XXXXXX")
xcrun simctl terminate "$device" "$bundle" || true
if [[ ${4:-} = profile ]];then
  data="$data/profile"
  export SIMCTL_CHILD_PET_PROFILE=1 PET_PROFILE=1
fi
SIMCTL_CHILD_PET_FILM=1 xcrun simctl launch "$device" "$bundle"
PET_FILM="$dir" "$mac" &
pid=$!
trap 'if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true;fi' EXIT
for ((i=0;i<70;i++));do
  [[ -f "$dir/ready" && -f "$data/ready" ]] && break
  sleep 1
done
test -f "$dir/ready" && test -f "$data/ready" || { echo "Both recorders must be ready";exit 1; }
epoch=$(ruby -e 'puts Time.now.to_f + 5')
for dest in "$dir" "$data"; do
  echo "$epoch" > "$dest/start.tmp"
  mv "$dest/start.tmp" "$dest/start"
done
for ((i=0;i<145;i++));do
  [[ -f "$dir/done" && -f "$data/done" ]] && break
  sleep 1
done
sysctl -n hw.model > "$out/machine.txt"
for dest in "$dir" "$data";do
  if [[ ${4:-} = profile ]];then
    for f in "$dest"/*-*.csv;do cp "$f" "$out/profile-${f##*/}";done
  else
    cp "$dest"/*.mp4 "$dest"/*-*.csv "$out/"
  fi
  grep -qx ok "$dest/done"
done
wait "$pid"
pid=
