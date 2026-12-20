#!/usr/bin/env bash
# Capture the two native processes against one start time. No frame replay.
set -euo pipefail
mac=${1:?Expected path to Mac recorder}
app=${2:?Expected path to simulator app}
out=${3:?Expected new output directory}
mkdir -p "$out"
work=$(mktemp -d "${TMPDIR:?}/cascade-rec.XXXXXX")
device=$(xcrun simctl create CascadeFilm 'iPhone 17')
capture=
recorder=
cleanup() {
  if [[ -n "$capture" ]]; then kill -INT "$capture" 2>/dev/null || true; fi
  if [[ -n "$recorder" ]]; then kill "$recorder" 2>/dev/null || true; fi
  xcrun simctl delete "$device"
}
trap cleanup EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl ui "$device" appearance light
xcrun simctl install "$device" "$app"
bundle=com.assetpipeline.cascade.CascadeDemo
data="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents"
"$mac" "$work" "$out/mac.mp4" > "$out/mac.txt" &
recorder=$!
for ((i=0; i<240; i++)); do
  if [[ -f "$work/mac-ready" ]]; then break; fi
  kill -0 "$recorder" || { cat "$out/mac.txt"; exit 1; }
  sleep 1
done
test -f "$work/mac-ready" || { echo "Mac did not prepare"; exit 1; }
echo "Mac scenes ready"
SIMCTL_CHILD_CASCADE_RECORD=1 xcrun simctl launch "$device" "$bundle"
for ((i=0; i<90; i++)); do [[ -f "$data/ready" ]] && break; sleep 1; done
test -f "$data/ready" || { echo "Phone did not prepare"; exit 1; }
echo "Phone ready"
xcrun simctl io "$device" recordVideo --codec=h264 "$work/raw.mp4" >"$work/record.log" 2>&1 &
capture=$!
for ((i=0; i<200; i++)); do
  if grep -iq 'recording started' "$work/record.log" || [[ -s "$work/raw.mp4" ]]; then break; fi
  kill -0 "$capture" || { cat "$work/record.log"; exit 1; }
  sleep 0.05
done
kill -0 "$recorder" || { cat "$out/mac.txt"; exit 1; }
echo "Recording started"
epoch=$(python3 -c 'import time; print(time.time()+3)')
for dir in "$work" "$data"; do
  echo "$epoch" > "$dir/start.tmp"
  mv "$dir/start.tmp" "$dir/start"
done
mac_status=0
wait "$recorder" || mac_status=$?
recorder=
cat "$out/mac.txt"
sleep 1
kill -INT "$capture"
wait "$capture" || test "$?" = 130
capture=
if [[ -s "$work/raw.mp4" ]]; then cp "$work/raw.mp4" "$out/simulator.mp4"; fi
cp "$data/beats.txt" "$out/iphone.txt"
test "$mac_status" = 0
python3 - "$out" <<'PY'
from pathlib import Path
import sys
folder=Path(sys.argv[1])
def read(platform):
    return [line.split() for line in (folder/(platform+'.txt')).read_text().splitlines() if 'demo-' in line]
mac, phone = read('mac'),read('iphone')
if len(mac)!=6 or len(phone)!=6: sys.exit('Missing recorded beat')
for i,(a,b) in enumerate(zip(mac,phone)):
    if a[1:]!=b[1:] or max(abs(float(v[0])-i*5) for v in (a,b))>0.25: sys.exit('Story lost synchronization')
print('Six matching beats in both native apps')
PY
# Remove the phone pre-roll. Nothing in the story is sped up or retimed.
# simctl emits variable-frame-rate samples only on display changes. Seek
# after decoding so the frame spanning the cut survives the pre-roll.
ffmpeg -loglevel error -i "$work/raw.mp4" -vf 'fps=30,trim=start=3:duration=30,setpts=PTS-STARTPTS' \
  -an -c:v libx264 -preset veryfast -pix_fmt yuv420p -crf 17 "$out/iphone.mp4"
# A scene mount can precede first paint. Keep both solo tracks intact.
# Trim one lead-in on the paired cut, with no edits inside the story.
offsets=$(python3 "$(dirname "$0")/alignment.py" "$out")
read -r mac_skip phone_skip <<< "$offsets"
ffmpeg -loglevel error -i "$out/mac.mp4" -i "$out/iphone.mp4" -filter_complex \
  "[0:v]trim=start=${mac_skip},setpts=PTS-STARTPTS,scale=1350:960,setsar=1[mac];[1:v]trim=start=${phone_skip},setpts=PTS-STARTPTS,scale=-2:960,setsar=1[phone];[mac][phone]hstack=inputs=2:shortest=1[v]" \
  -map '[v]' -an -fps_mode vfr -preset veryfast -crf 17 -c:v libx264 -pix_fmt yuv420p "$out/together.mp4"
for name in mac iphone together; do
  duration=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out/$name.mp4")
  echo "$name $duration seconds"
  trimmed=0
  if [[ "$name" = together ]]; then trimmed=$(awk -v m="$mac_skip" -v p="$phone_skip" 'BEGIN {print m+p}'); fi
  awk -v sec="$duration" -v cut="$trimmed" 'BEGIN {exit (sec+cut < 29.5 || sec+cut > 30.5)}'
done
mv "$out/simulator.mp4" "$work/simulator.mp4"
for t in 2 7 12 17 22 27; do
  ffmpeg -loglevel error -ss "$t" -i "$out/together.mp4" -frames:v 1 "$out/frame-$t.png"
done
