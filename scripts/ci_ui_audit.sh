#!/usr/bin/env bash
# The general smoke harness permits skips and its iOS probe runs HIGHost.
# Release checks require actual Cascade captures from the downloaded builds.
set -euo pipefail
platform=$1
surface=$platform
mkdir -p tmp/audit
MAGICK_BIN=$(command -v magick) || { echo "Missing magick" >&2; exit 1; }
export MAGICK_BIN
"$MAGICK_BIN" -version
crystal build scripts/visual_diff.cr -o "$RUNNER_TEMP/diff-screen"
case "$platform" in
  web)
    surface=web-desktop
    crystal build scripts/cdp_probes/screenshot_probe.cr -o "$RUNNER_TEMP/capture"
    crystal build scripts/cdp_probes/axe_probe.cr -o "$RUNNER_TEMP/axe"
    ;;
  ios)
    tar xf CascadeDemo.tar
    device=$(xcrun simctl create Cascade 'iPhone 17')
    xcrun simctl bootstatus "$device" -b
    xcrun simctl install "$device" CascadeDemo.app
    ;;
  macos) test -x "$DEMO/macos/bin/cascade" ;;
  *) echo "Unknown audit platform: $platform" >&2; exit 1 ;;
esac

failed=0
for slug in demo-sign-in demo-dashboard demo-detail demo-settings demo-tier-three; do
  echo "I-1 $platform $slug"
  actual="$PWD/tmp/audit/$slug.png"
  baseline="docs/initiative-cross-platform-ui/baselines/$surface/$slug-light.png"
  case "$platform" in
    web)
      test -s "output/initiative-demo/$slug-light.html"
      "$RUNNER_TEMP/capture" --slug "$slug" --out "$actual"
      echo "I-6 $platform $slug"
      "$RUNNER_TEMP/axe" --slug "$slug" || failed=1
      ;;
    macos)
      HIG_CAPTURE_2X=0 DEMO_SLUG="$slug" DEMO_APPEARANCE=light HIG_SCREENSHOT_PATH="$PWD/tmp/audit/$slug-native.png" "$DEMO/macos/bin/cascade"
      HIG_CAPTURE_2X=1 DEMO_SLUG="$slug" DEMO_APPEARANCE=light HIG_SCREENSHOT_PATH="$actual" "$DEMO/macos/bin/cascade"
      ;;
    ios)
      app=com.assetpipeline.cascade.CascadeDemo
      xcrun simctl launch "$device" "$app" -DemoSlug "$slug"
      # The simulator may still show a solid launch frame under the status
      # bar. Wait for content in the center, never retry a visual mismatch.
      for attempt in 1 2 3 4 5; do
        sleep 3
        xcrun simctl io "$device" screenshot "$actual"
        colors=$("$MAGICK_BIN" "$actual" -gravity center -crop '100%x50%+0+0' -format '%k' info:)
        if (( colors > 1 )); then break; fi
        if (( attempt == 5 )); then
          echo "No iOS content for $slug after 5 captures" >&2
          exit 1
        fi
        mv "$actual" "tmp/audit/$slug-launch-$attempt.png"
      done
      if [[ "$slug" == demo-sign-in || "$slug" == demo-dashboard ]]; then
        sleep 9
        xcrun simctl io "$device" screenshot "tmp/audit/$slug-late.png"
        xcrun simctl spawn "$device" log show --last 2m --predicate 'eventMessage BEGINSWITH "CascadeProbe"' --style compact
      fi
      xcrun simctl terminate "$device" "$app"
      ;;
  esac
  # ImageMagick may compare only the overlapping pixels of different sizes.
  size=$("$MAGICK_BIN" identify -format '%wx%h' "$actual")
  expected=$("$MAGICK_BIN" identify -format '%wx%h' "$baseline")
  echo "$slug captured $size, expected $expected"
  if [[ "$size" != "$expected" ]]; then failed=1; fi
  "$RUNNER_TEMP/diff-screen" --baseline "$baseline" --actual "$actual" \
    --out "tmp/audit/$slug-diff.png" || failed=1
done
if [[ "$platform" == ios && -d Products ]]; then
  xcodebuild test-without-building -xctestrun Products/*.xctestrun \
    -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
    -only-testing:CascadeDemoUITests/CascadeVisualTests/testSignIn \
    -only-testing:CascadeDemoUITests/CascadeVisualTests/testDashboard
fi
exit "$failed"
