#!/usr/bin/env bash
# Run after the checkpoint pass on the dedicated simulator device.
set -euo pipefail
device=$1
mac=$2
out=$3
if [[ $device == mac-only && ${4:-} == profile ]]; then
  PET_PROFILE=1 exec bash "$(dirname "$0")/mac_take.sh" "$mac" "$out"
fi
bundle=org.amberframework.PetTracker
data="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents"
dir=$(mktemp -d "$RUNNER_TEMP/petfilm.XXXXXX")
xcrun simctl terminate "$device" "$bundle" || true
recorder=
if [[ ${4:-} = profile ]];then
  export SIMCTL_CHILD_PET_PROFILE=1 PET_PROFILE=1
elif [[ -n ${PET_SIMULATOR_WINDOW:-} ]]; then
  mkdir "$dir/windows"
  export SIMCTL_CHILD_PET_WINDOW_CAPTURE=1 PET_WINDOW_CAPTURE=1
  /usr/bin/time -l swiftc -O -swift-version 5 -parse-as-library -module-cache-path "$RUNNER_TEMP/window-modules" \
    "$(dirname "$0")/../../spec/pet_tracker/window_capture.swift" -o "$dir/WindowCapture"
fi
# Give each launch a fresh rendezvous. Old ready/start/done files can
# otherwise satisfy the next handshake before the app even starts.
session=$(basename "$dir")
data="$data/$session"
SIMCTL_CHILD_PET_FILM="$session" xcrun simctl launch "$device" "$bundle"
PET_FILM="$dir" "$mac" &
pid=$!
cleanup() {
  for process in "$pid" "$recorder"; do
    if [[ -n "$process" ]];then kill "$process" 2>/dev/null || true; fi
  done
}
trap cleanup EXIT
for ((i=0;i<70;i++));do
  [[ -f "$dir/ready" && -f "$data/ready" ]] && break
  kill -0 "$pid"
  sleep 1
done
test -f "$dir/ready" && test -f "$data/ready" || { echo "Both recorders must be ready";exit 1; }
if [[ -d "$dir/windows" ]]; then
  "$dir/WindowCapture" "$dir/windows" "$pid" "$PET_SIMULATOR_WINDOW" &
  recorder=$!
  for ((i=0;i<30;i++));do
    [[ -f "$dir/windows/ready" ]] && break
    kill -0 "$recorder"
    sleep 1
  done
  test -f "$dir/windows/ready"
fi
epoch=$(ruby -e 'puts Time.now.to_f + 5')
if [[ -n "$recorder" ]];then echo "$epoch" > "$dir/windows/start.tmp"; mv "$dir/windows/start.tmp" "$dir/windows/start"; fi
for dest in "$dir" "$data"; do
  echo "$epoch" > "$dest/start.tmp"
  mv "$dest/start.tmp" "$dest/start"
done
for ((i=0;i<145;i++));do
  [[ -f "$dir/done" && -f "$data/done" ]] && break
  [[ -f "$dir/done" ]] || kill -0 "$pid" 2>/dev/null || break
  sleep 1
done
for dest in "$dir" "$data"; do
  grep -qx ok "$dest/done" || { echo "Recording failed or timed out in $dest" >&2; exit 1; }
done
sysctl -n hw.model > "$out/machine.txt"
for dest in "$dir" "$data";do
  if [[ ${4:-} = profile ]];then
    for f in "$dest"/*-*.csv;do cp "$f" "$out/profile-${f##*/}";done
  elif [[ -n "$recorder" ]]; then
    cp "$dest"/*-*.csv "$out/"
  else
    cp "$dest"/*.mp4 "$dest"/*-*.csv "$out/"
  fi
done
wait "$pid"
pid=
if [[ -n "$recorder" ]];then
  wait "$recorder"
  recorder=
  cp "$dir/windows/"*.mp4 "$dir/windows/"*-samples.csv "$out/"
fi
rm -rf "$dir" "$data"
