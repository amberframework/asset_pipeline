#!/usr/bin/env bash
# Accept a built simulator app and the report destination.
set -euo pipefail
app=${1:?Expected path to CascadeDemo.app}
report=${2:?Expected output file}
device=$(xcrun simctl create CascadeBounds 'iPhone 17 Pro Max')
trap 'xcrun simctl delete "$device"' EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
bundle=com.assetpipeline.cascade.CascadeDemo
data=$(xcrun simctl get_app_container "$device" "$bundle" data)
file=$data/Documents/layout.txt
SIMCTL_CHILD_CASCADE_LAYOUT=1 xcrun simctl launch "$device" "$bundle"
for ((i=0; i<150; i++)); do
  if [[ -f "$file" ]] && grep -q '^DONE' "$file"; then break; fi
  sleep 1
done
cp "$file" "$report"
grep -E '^(PASS|FAIL)' "$report"
grep -q '^DONE' "$report"
test "$(grep -Ec '^(PASS|FAIL)' "$report")" = 32
test "$(grep -c '^FAIL 320x568' "$report")" = 2
! grep -E '^FAIL (375|402|440)' "$report" || exit 1
