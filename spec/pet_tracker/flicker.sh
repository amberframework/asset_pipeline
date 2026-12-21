#!/usr/bin/env bash
# Use a flicker-enabled build: on a dedicated iPhone simulator, or on the Mac.
#
#   bash spec/pet_tracker/flicker.sh "$device" "$out"
#   bash spec/pet_tracker/flicker.sh mac "$out" path/to/PetTracker.app
#
# The app signs in, then samples every display frame and commit around each
# route transition and each theme change. It fails when a sample after a
# transition's end shows any page other than the destination, when the
# departing sign-in page grows more opaque or shows its resting button, or
# when a theme change recolors the window over more than one commit. On the
# simulator the recording must also show no page that returns for one to
# three frames.
set -euo pipefail
device=${1:?iPhone simulator UDID, or mac}
out=${2:?Evidence directory}
mkdir -p "$out"
if [[ $device == mac ]]; then
  app=${3:?Mac app bundle built with the flicker argument}
  data="$out/app"
  rm -rf "$data"
  mkdir -p "$data"
  # Launch only this build, wait for its report, then quit it.
  PET_FLICKER="$data" PET_FLICKER_QUIT=1 "$app/Contents/MacOS/PetTracker" >"$out/app.log" 2>&1 &
  pid=$!
  trap 'kill "$pid" 2>/dev/null || true' EXIT
  for ((i=0;i<180;i++));do
    [[ -f "$data/done" ]] && break
    sleep 1
  done
  test -f "$data/done" || { echo "Flicker spec did not finish" >&2; exit 1; }
  sleep 1
  kill "$pid" 2>/dev/null || true
  trap - EXIT
  cp "$data"/{done,flicker.txt,frames.csv} "$out/"
  cat "$out/flicker.txt"
  grep -qx ok "$out/done"
  exit
fi
bundle=org.amberframework.PetTracker
data="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents/flicker"
rm -rf "$data"
# Record the display as a second, pixel-level witness.
xcrun simctl io "$device" recordVideo --codec h264 --force "$out/iphone.mp4" 2>"$out/recorder.log" &
recorder=$!
trap 'kill -INT "$recorder" 2>/dev/null || true' EXIT
sleep 2
SIMCTL_CHILD_PET_FLICKER=1 xcrun simctl launch --terminate-running-process "$device" "$bundle"
for ((i=0;i<180;i++));do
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
