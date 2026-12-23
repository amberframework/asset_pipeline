#!/usr/bin/env bash
# Use the two focus-enabled builds and a dedicated simulator with fresh data.
set -euo pipefail
device=${1:?iPhone simulator UDID}
mac=${2:?Mac PetTracker executable}
out=${3:?Evidence directory}
mkdir -p "$out/mac" "$out/iphone"
PET_FOCUS="$out/mac" "$mac"
bundle=org.amberframework.PetTracker
data="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents/focus"
test ! -e "$data/done" || { echo "Focus evidence directory already used"; exit 1; }
SIMCTL_CHILD_PET_FOCUS=1 xcrun simctl launch --terminate-running-process "$device" "$bundle"
for ((i=0;i<40;i++));do
  [[ -f "$data/done" ]] && break
  sleep 1
done
cp "$data"/*.png "$data"/{done,focus.txt} "$out/iphone/"
for platform in mac iphone; do
  cat "$out/$platform/focus.txt"
  grep -qx ok "$out/$platform/done"
done
