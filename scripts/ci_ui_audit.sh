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
    app=
    device=$(xcrun simctl create Cascade 'iPhone 17')
    trap '
      if [[ -n "$app" ]]; then xcrun simctl terminate "$device" "$app" || true; fi
      xcrun simctl shutdown "$device" || true
      xcrun simctl delete "$device"
    ' EXIT
    xcrun simctl bootstatus "$device" -b
    xcrun simctl install "$device" CascadeDemo.app
    ;;
  macos)
    if [[ ! -x "$DEMO/macos/bin/cascade" ]]; then
      echo "Missing executable: $DEMO/macos/bin/cascade" >&2
      exit 1
    fi
    ;;
esac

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
    macos)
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
      xcrun simctl terminate "$device" "$app"
      app=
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
