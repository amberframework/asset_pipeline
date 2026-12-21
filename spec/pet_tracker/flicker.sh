#!/usr/bin/env bash
# Use a flicker-enabled simulator build on a dedicated iPhone simulator.
# The app samples every display frame and commit around each route
# transition and fails when one after the transition's end shows any page
# other than the destination. The recording must show no page that
# returns for one to three frames.
set -euo pipefail
device=${1:?iPhone simulator UDID}
out=${2:?Evidence directory}
mkdir -p "$out"
bundle=org.amberframework.PetTracker
data="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents/flicker"
rm -rf "$data"
# Record the display as a second, pixel-level witness.
xcrun simctl io "$device" recordVideo --codec h264 --force "$out/iphone.mp4" 2>"$out/recorder.log" &
recorder=$!
trap 'kill -INT "$recorder" 2>/dev/null || true' EXIT
sleep 2
SIMCTL_CHILD_PET_FLICKER=1 xcrun simctl launch --terminate-running-process "$device" "$bundle"
for ((i=0;i<120;i++));do
  [[ -f "$data/done" ]] && break
  sleep 1
done
test -f "$data/done" || { echo "Flicker spec did not finish" >&2; exit 1; }
cp "$data"/{done,flicker.txt,frames.csv} "$out/"
kill -INT "$recorder"
wait "$recorder" || true
trap - EXIT
xcrun simctl terminate "$device" "$bundle" || true
cat "$out/flicker.txt"
status=0
ruby "$(dirname "$0")/flicker_frames.rb" "$out/iphone.mp4" | tee "$out/frames.txt" || status=1
grep -qx ok "$out/done" || status=1
exit $status
