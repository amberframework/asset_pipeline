#!/usr/bin/env bash
# The general smoke harness permits skips and its iOS probe runs HIGHost.
# Release checks require actual Cascade captures from the downloaded builds.
set -euo pipefail
platform=${1:-}
case "$platform" in
  web) surface=web-desktop ;;
  macos|ios) surface=$platform ;;
  *) echo "Unknown audit platform: $platform" >&2; exit 1 ;;
esac
MAGICK_BIN=$(command -v magick) || { echo "Missing magick" >&2; exit 1; }
export MAGICK_BIN
"$MAGICK_BIN" -version
mkdir -p tmp/audit
crystal build scripts/visual_diff.cr -o "$RUNNER_TEMP/diff-screen"
case "$platform" in
  web)
    crystal build scripts/cdp_probes/screenshot_probe.cr -o "$RUNNER_TEMP/capture"
    crystal build scripts/cdp_probes/axe_probe.cr -o "$RUNNER_TEMP/axe"
    ;;
  ios)
    tar xf CascadeDemo.tar
    app=com.assetpipeline.cascade.CascadeDemo
    running=
    device=$(xcrun simctl create Cascade 'iPhone 17')
    trap '
      if [[ -n "$running" ]]; then xcrun simctl terminate "$device" "$app" || true; fi
      xcrun simctl shutdown "$device" || true
      xcrun simctl delete "$device"
    ' EXIT
    xcrun simctl bootstatus "$device" -b
    # The status bar is part of every picture, so its clock and icons are fixed.
    xcrun simctl status_bar "$device" override --time 9:41 --dataNetwork wifi \
      --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 \
      --batteryState charged --batteryLevel 100
    xcrun simctl install "$device" CascadeDemo.app
    signal="$(xcrun simctl get_app_container "$device" "$app" data)/tmp/cascade-drawn"
    ;;
  macos)
    if [[ ! -x "$DEMO/macos/bin/cascade" ]]; then
      echo "Missing executable: $DEMO/macos/bin/cascade" >&2
      exit 1
    fi
    ;;
esac

# Launch one screen and wait until the app reports it as drawn, at most 30
# seconds. The app writes the slug from DrawnSignal.swift.
launch_ios_screen() {
  local slug=$1 waited
  rm -f "$signal"
  running=yes
  if ! xcrun simctl launch "$device" "$app" -DemoSlug "$slug" -DrawnSignal cascade-drawn; then
    echo "Could not launch $slug" >&2
    exit 1
  fi
  for (( waited = 0; waited < 30; waited++ )); do
    if [[ -f "$signal" && "$(cat "$signal")" == "$slug" ]]; then return 0; fi
    sleep 1
  done
  return 1
}

# Photograph the display until two pictures in a row are identical, so a
# running animation is over. The tenth picture stands if it keeps moving.
photograph_ios_screen() {
  local slug=$1 output=$2 picture
  xcrun simctl io "$device" screenshot "$output"
  for picture in 2 3 4 5 6 7 8 9 10; do
    sleep 1
    mv "$output" "$output.previous"
    xcrun simctl io "$device" screenshot "$output"
    if cmp -s "$output" "$output.previous"; then
      rm "$output.previous"
      return
    fi
  done
  rm "$output.previous"
  echo "::warning title=iOS screen keeps moving::$slug still changed in picture $picture"
}

# Only a launch that shows nothing is repeated, at most twice, and each one is
# reported. A picture that differs from its reference is never taken again.
capture_ios_screen() {
  local slug=$1 output=$2 launch reason colors
  for launch in 1 2 3; do
    reason=
    if launch_ios_screen "$slug"; then
      photograph_ios_screen "$slug" "$output"
      colors=$("$MAGICK_BIN" "$output" -gravity center -crop '100%x50%+0+0' -format '%k' info:)
      if (( colors <= 1 )); then reason="the app reported a drawn screen, the display is one color"; fi
    else
      reason="no drawn signal after 30 seconds"
      xcrun simctl io "$device" screenshot "$output"
    fi
    # An app that quit by itself has nothing to terminate. Before its screen
    # was drawn that is one more blank launch, afterward it is a crash.
    if ! xcrun simctl terminate "$device" "$app" && [[ -z "$reason" ]]; then
      echo "The app quit after it had drawn $slug" >&2
      exit 1
    fi
    running=
    if [[ -z "$reason" ]]; then return; fi
    echo "::warning title=Blank iOS launch::$slug launch $launch of 3: $reason"
    mv "$output" "${output%.png}-blank-$launch.png"
  done
  echo "No iOS content for $slug after 3 launches" >&2
  exit 1
}

capture_macos_screen() {
  HIG_CAPTURE_2X=1 DEMO_SLUG="$1" DEMO_APPEARANCE=light HIG_SCREENSHOT_PATH="$2" "$DEMO/macos/bin/cascade"
}

failed=0
for slug in demo-sign-in demo-dashboard demo-detail demo-settings demo-tier-three; do
  echo "I-1 $platform $slug"
  actual="$PWD/tmp/audit/$slug.png"
  baseline="docs/initiative-cross-platform-ui/baselines/$surface/$slug-light.png"
  case "$platform" in
    web)
      html="output/initiative-demo/$slug-light.html"
      if [[ ! -s "$html" ]]; then
        echo "Missing web HTML: $html" >&2
        exit 1
      fi
      "$RUNNER_TEMP/capture" --slug "$slug" --out "$actual"
      echo "I-6 $platform $slug"
      "$RUNNER_TEMP/axe" --slug "$slug" || failed=1
      ;;
    macos|ios)
      # Five pictures of the same app show how far a screen repeats. They have
      # to agree within the screen's own limit; the first meets the reference.
      "capture_${platform}_screen" "$slug" "$actual"
      spread=
      for picture in 2 3 4 5; do
        again="$PWD/tmp/audit/$slug-again-$picture.png"
        "capture_${platform}_screen" "$slug" "$again"
        if ! report=$("$RUNNER_TEMP/diff-screen" --baseline "$actual" --actual "$again" \
          --tolerance "${baseline%.png}.tolerance.json" --out "${again%.png}-diff.png"); then
          echo "$platform $slug picture $picture differs from picture 1: $report" >&2
          failed=1
        fi
        spread="$spread $(sed -n 's/.*pixel_diff=\([-0-9]*\).*/\1/p' <<< "$report")"
      done
      echo "$platform $slug pictures 2 to 5 differ from picture 1 by$spread pixels"
      ;;
  esac
  # ImageMagick may compare only the overlapping pixels of different sizes.
  size=$("$MAGICK_BIN" identify -format '%wx%h' "$actual")
  expected=$("$MAGICK_BIN" identify -format '%wx%h' "$baseline")
  if [[ "$size" != "$expected" ]]; then
    echo "Size mismatch for $platform $slug: captured $size, expected $expected" >&2
    failed=1
    continue
  fi
  echo "$platform $slug captured $size, expected $expected"
  if ! "$RUNNER_TEMP/diff-screen" --baseline "$baseline" --actual "$actual" \
    --out "tmp/audit/$slug-diff.png"; then
    echo "Visual comparison failed for $platform $slug" >&2
    failed=1
  fi
done
exit "$failed"
