#!/usr/bin/env bash
# Exercise the release result checks without a compiler, browser or simulator.
set -euo pipefail
root=$PWD
RUNNER_TEMP=$(mktemp -d "${TMPDIR:-/tmp}/ui.XXXXXXXX")
export RUNNER_TEMP
trap 'rm -rf "$RUNNER_TEMP"' EXIT
export PATH="$RUNNER_TEMP:$PATH" GITHUB_STEP_SUMMARY="$RUNNER_TEMP/summary"
cd "$RUNNER_TEMP"
reject() {
  local expected_status=$1 diagnostic=$2 status=0
  shift 2
  "$@" > log 2>&1 || status=$?
  if [[ "$status" != "$expected_status" ]] || ! grep -Fx "$diagnostic" log; then
    cat log >&2
    echo "Expected exit $expected_status and '$diagnostic', got exit $status" >&2
    exit 1
  fi
}
cat > make <<'MAKE'
#!/bin/bash
echo "$REPORT"
exit "$RESULT"
MAKE
chmod +x make
export RESULT=0 REPORT='1 example, 0 failures, 0 errors, 0 pending'
reject 1 'Missing make target' bash "$root/scripts/ci_ui_specs.sh"
reject 1 'Missing make target' bash "$root/scripts/ci_ui_specs.sh" ''
bash "$root/scripts/ci_ui_specs.sh" test-web
grep -Fx "$REPORT" "$GITHUB_STEP_SUMMARY"
for REPORT in '' '0 examples, 0 failures, 0 errors, 0 pending'; do
  reject 1 'No examples reported by test-web' bash "$root/scripts/ci_ui_specs.sh" test-web
done
REPORT=$'\t Executed 3 tests, with 0 failures\n\t Executed 12 tests, with 2 tests skipped and 0 failures' \
  bash "$root/scripts/ci_ui_specs.sh" test-swift
grep -F 'Executed 12 tests, with 2 tests skipped' "$GITHUB_STEP_SUMMARY"
if grep -F 'Executed 3 tests' "$GITHUB_STEP_SUMMARY"; then exit 1; fi
REPORT=$'\t Executed 0 tests, with 0 failures' reject 1 'No examples reported by test-swift' \
  bash "$root/scripts/ci_ui_specs.sh" test-swift
RESULT=1 REPORT=$'\t Executed 12 tests, with 1 failure' reject 1 'test-swift failed with exit status 1' \
  bash "$root/scripts/ci_ui_specs.sh" test-swift
RESULT=2 REPORT='1 example, 1 failure' reject 2 'test-web failed with exit status 2' \
  bash "$root/scripts/ci_ui_specs.sh" test-web

audit="$root/scripts/ci_ui_audit.sh"
reject 1 'Unknown audit platform: ' bash "$audit"
reject 1 'Unknown audit platform: android' bash "$audit" android
# Hide any ImageMagick installed on the host.
reject 1 'Missing magick' env PATH="$RUNNER_TEMP" /bin/bash "$audit" web
export DEMO=demo
mkdir -p "$DEMO/macos/bin" output/initiative-demo
printf '%s\n' demo-sign-in demo-dashboard demo-detail demo-settings demo-tier-three > expected
while read -r slug; do echo page > "output/initiative-demo/$slug-light.html"; done < expected
cat > "$DEMO/macos/bin/cascade" <<'HOST'
#!/bin/bash
test "$HIG_CAPTURE_2X" = 1 || exit 1
echo "$DEMO_SLUG" > "$HIG_SCREENSHOT_PATH"
HOST
cat > crystal <<'COMPILER'
#!/bin/bash
case "$2" in
  scripts/visual_diff.cr) cp compare "$4" ;;
  scripts/cdp_probes/screenshot_probe.cr) cp capture-page "$4" ;;
  scripts/cdp_probes/axe_probe.cr) cp scan-page "$4" ;;
  *) exit 1 ;;
esac
COMPILER
printf '#!/bin/bash\necho "$2" > "$4"\n' > capture-page
cat > scan-page <<'SCAN'
#!/bin/bash
echo "$2" >> scans
if [[ "$2" = "$FAIL_SCAN" ]]; then
  echo "axe_probe: FAIL slug=$2 violations=1" >&2
  exit 1
fi
SCAN
cat > compare <<'COMPARE'
#!/bin/bash
slug=$(head -1 "$4") || exit 1
if [[ "$2" = "$PWD/tmp/audit/$slug.png" ]]; then
  # One picture of a screen against its first picture.
  [[ "$6" = "docs/initiative-cross-platform-ui/baselines/$SURFACE/$slug-light.tolerance.json" ]] || exit 1
  echo "$4" >> pictures
  if [[ "$4" = "$PWD/tmp/audit/$DRIFT.png" ]]; then echo '[FAIL] pixel_diff=5001 max=5000'; exit 1; fi
  echo '[PASS] pixel_diff=5000 max=5000'
  exit
fi
echo "$slug" >> screens
[[ "$2" = "docs/initiative-cross-platform-ui/baselines/$SURFACE/$slug-light.png" && "$slug" != "$FAIL_SCREEN" ]]
COMPARE
cat > magick <<'MAGICK'
#!/bin/bash
if [[ "$1" = -version ]]; then exit 0; fi
if [[ "$1" = *.png ]]; then
  if grep -qx blank "$1"; then echo 1; else echo 2; fi
  exit
fi
[[ "$1 $2 $3" = 'identify -format %wx%h' ]] || exit 1
echo "$4" >> measured
if [[ "$4" = */tmp/audit/demo-sign-in.png && "$WRONG_SIZE" = 1 ]]; then
  echo "$BAD_SIZE"
  exit
fi
echo "$SIZE"
MAGICK
chmod +x crystal capture-page scan-page compare magick "$DEMO/macos/bin/cascade"
check_screens() {
  : > screens
  : > measured
  bash "$audit" "$1" > log
  diff expected screens
  while read -r slug; do
    grep -Fxq "$PWD/tmp/audit/$slug.png" measured
    grep -Fxq "docs/initiative-cross-platform-ui/baselines/$SURFACE/$slug-light.png" measured
    grep -Fx "$1 $slug captured $SIZE, expected $SIZE" log
  done < expected
}
export SURFACE=web-desktop SIZE=1280x800
check_screens web
diff expected scans
: > scans
: > screens
FAIL_SCAN=demo-sign-in reject 1 'axe_probe: FAIL slug=demo-sign-in violations=1' bash "$audit" web
diff expected scans
diff expected screens
: > output/initiative-demo/demo-sign-in-light.html
reject 1 'Missing web HTML: output/initiative-demo/demo-sign-in-light.html' bash "$audit" web
rm output/initiative-demo/demo-sign-in-light.html
reject 1 'Missing web HTML: output/initiative-demo/demo-sign-in-light.html' bash "$audit" web

# Pictures 2 to 5 of every screen meet picture 1, and the spread is listed.
check_spread() {
  while read -r slug; do
    for picture in 2 3 4 5; do echo "$PWD/tmp/audit/$slug-again-$picture.png"; done
  done < expected | diff - pictures
  while read -r slug; do
    grep -Fx "$1 $slug pictures 2 to 5 differ from picture 1 by 5000 5000 5000 5000 pixels" log
  done < expected
}
export SURFACE=macos SIZE=1440x1280
: > pictures
check_screens macos
check_spread macos
# One pixel past the limit in one later picture is a failure.
DRIFT=demo-detail-again-5 reject 1 \
  'macos demo-detail picture 5 differs from picture 1: [FAIL] pixel_diff=5001 max=5000' bash "$audit" macos
grep -Fx 'macos demo-detail pictures 2 to 5 differ from picture 1 by 5000 5000 5000 5001 pixels' log
# The first failure must survive all four later successes.
: > screens
FAIL_SCREEN=demo-sign-in reject 1 'Visual comparison failed for macos demo-sign-in' bash "$audit" macos
diff expected screens
export BAD_SIZE
for BAD_SIZE in 1439x1280 1441x1280 1440x1279 1440x1281; do
  : > screens
  WRONG_SIZE=1 reject 1 "Size mismatch for macos demo-sign-in: captured $BAD_SIZE, expected 1440x1280" bash "$audit" macos
  tail -n +2 expected | diff - screens
done
rm "$DEMO/macos/bin/cascade"
reject 1 'Missing executable: demo/macos/bin/cascade' bash "$audit" macos

# The fake app signals from launch SIGNAL_AT on, or once SIGNAL_AFTER seconds
# have passed. Its display has content from launch CONTENT_AT on, and its
# pictures stop changing at picture STILL_AT. It quits by itself while starting
# before launch RUNS_FROM, or after picture QUIT_AFTER.
cat > xcrun <<'SIMULATOR'
#!/bin/bash
echo "$*" >> simctl
case "$2" in
  create) test "$4" = 'iPhone 17' && echo device ;;
  bootstatus) if [[ "$FAIL_BOOT" = 1 ]]; then echo 'Boot failed' >&2; exit 2; fi ;;
  status_bar)
    [[ "$*" = 'simctl status_bar device override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100' ]] || exit 1
    ;;
  get_app_container) [[ "$5" = data ]] && echo "$PWD/container" ;;
  launch)
    test ! -e launched || exit 1
    test "$FAIL_LAUNCH" != 1 || exit 1
    test ! -e container/tmp/cascade-drawn || exit 1
    [[ "$5 $7 $8" = '-DemoSlug -DrawnSignal cascade-drawn' ]] || exit 1
    echo "$6" > launched
    echo 0 > shots
    echo $(($(cat launches) + 1)) > launches
    if (( $(cat launches) < RUNS_FROM )); then rm launched; exit; fi
    if (( $(cat launches) >= SIGNAL_AT )); then echo -n "$6" > container/tmp/cascade-drawn; fi
    ;;
  io)
    count=$(($(cat shots) + 1))
    echo "$count" > shots
    if [[ ! -e launched ]]; then echo home > "$5"; exit; fi
    if (( $(cat launches) < CONTENT_AT )); then echo blank > "$5"; exit; fi
    { cat launched; if (( count < STILL_AT )); then echo "$count"; fi; } > "$5"
    if (( count == QUIT_AFTER )); then rm launched; fi
    ;;
  terminate)
    if [[ ! -e launched ]]; then echo 'found nothing to terminate' >&2; exit 3; fi
    rm launched
    ;;
esac
SIMULATOR
cat > sleep <<'SLEEP'
#!/bin/bash
echo x >> sleeps
if (( $(wc -l < sleeps) == SIGNAL_AFTER )); then echo -n "$(cat launched)" > container/tmp/cascade-drawn; fi
SLEEP
printf '#!/bin/bash\nexit 0\n' > tar
chmod +x xcrun sleep tar
mkdir -p container/tmp
export SURFACE=ios SIZE=1206x2622 SIGNAL_AT=1 CONTENT_AT=1 STILL_AT=1
export SIGNAL_AFTER=0 RUNS_FROM=1 QUIT_AFTER=0
printf '%s\n' 'simctl shutdown device' 'simctl delete device' > cleanup
FAIL_BOOT=1 reject 2 'Boot failed' bash "$audit" ios
tail -n 2 simctl | diff cleanup -
echo 'simctl terminate device com.assetpipeline.cascade.CascadeDemo' > teardown
cat cleanup >> teardown
fresh() {
  echo 0 > launches
  : > pictures
  : > screens
  : > sleeps
  : > simctl
}

fresh
check_screens ios
check_spread ios
test "$(cat launches)" = 25
tail -n 3 simctl | diff teardown -
if grep -F 'Blank iOS launch' log; then exit 1; fi

# Every blank launch is named, and the third may still succeed.
for blank in SIGNAL_AT CONTENT_AT; do
  if [[ $blank = SIGNAL_AT ]]; then reason='no drawn signal after 30 seconds'
  else reason='the app reported a drawn screen, the display is one color'; fi
  rm -f tmp/audit/*-blank-*.png
  fresh
  export "$blank=3"
  check_screens ios
  test "$(cat launches)" = 27
  for launch in 1 2; do
    grep -Fx "::warning title=Blank iOS launch::demo-sign-in launch $launch of 3: $reason" log
    test -s "tmp/audit/demo-sign-in-blank-$launch.png"
  done
  test "$(grep -Fc 'Blank iOS launch' log)" = 2
  fresh
  export "$blank=4"
  reject 1 'No iOS content for demo-sign-in after 3 launches' bash "$audit" ios
  test "$(cat launches)" = 3
  test ! -s screens
  tail -n 3 simctl | diff teardown -
  export "$blank=1"
done

# The app has 30 checks to report its screen, one second apart. Each of the 25
# good launches sleeps once more, between its two pictures.
fresh
SIGNAL_AT=2 SIGNAL_AFTER=29 check_screens ios
test "$(cat launches)" = 25
test "$(wc -l < sleeps)" -eq $((29 + 25))
if grep -F 'Blank iOS launch' log; then exit 1; fi
fresh
SIGNAL_AT=2 SIGNAL_AFTER=30 check_screens ios
test "$(cat launches)" = 26
test "$(wc -l < sleeps)" -eq $((30 + 25))
grep -Fx '::warning title=Blank iOS launch::demo-sign-in launch 1 of 3: no drawn signal after 30 seconds' log

# An app that quits while it starts is a blank launch too.
fresh
RUNS_FROM=3 check_screens ios
test "$(cat launches)" = 27
test "$(grep -Fc 'Blank iOS launch' log)" = 2
fresh
RUNS_FROM=4 reject 1 'No iOS content for demo-sign-in after 3 launches' bash "$audit" ios
test "$(cat launches)" = 3
tail -n 2 simctl | diff cleanup -
# One that quits after its screen was drawn has crashed.
fresh
QUIT_AFTER=2 reject 1 'The app quit after it had drawn demo-sign-in' bash "$audit" ios
test "$(cat launches)" = 1

# A moving screen is photographed until two pictures agree, ten at most.
fresh
STILL_AT=9 check_screens ios
if grep -F 'iOS screen keeps moving' log; then exit 1; fi
fresh
STILL_AT=10 check_screens ios
grep -Fx '::warning title=iOS screen keeps moving::demo-sign-in still changed in picture 10' log
test "$(cat shots)" = 10

# A picture that misses its reference is final: 25 launches, no more.
fresh
FAIL_SCREEN=demo-tier-three reject 1 'Visual comparison failed for ios demo-tier-three' bash "$audit" ios
test "$(cat launches)" = 25
fresh
FAIL_LAUNCH=1 reject 1 'Could not launch demo-sign-in' bash "$audit" ios
tail -n 3 simctl | diff teardown -

# Exercise the standalone AppKit lane with two distinguishable object files.
capture="$root/scripts/ci_ui_capture_spec.sh"
cat > clang <<'CLANG'
#!/bin/bash
set -eu
[[ "$1 $3 $5 $6" = "-c -o -fno-objc-arc -mmacosx-version-min=${MACOS_MINIMUM:-14.0}" ]] || exit 1
if [[ "$2" = "${FAIL_SOURCE:-}" ]]; then exit 7; fi
echo "$2" > "$4"
CLANG
cat > crystal-alpha <<'SPEC'
#!/bin/bash
set -eu
[[ "$0" = "${ACRYSTAL:-$RUNNER_TEMP/crystal-alpha}" ]] || exit 1
[[ -z "${CRYSTAL_WORKERS+x}" && "$MACOSX_DEPLOYMENT_TARGET" = "${MACOS_MINIMUM:-14.0}" ]] || exit 1
[[ "$1 $2 $3 $4" = 'spec spec/native_macos_capture/ -Dmacos --verbose' ]] || exit 1
[[ "$5" = --link-flags=* ]] || exit 1
read -r helper fixture <<< "${5#--link-flags=}"
grep -Fxq 'samples/cross_platform/macos_host/window_helper.m' "$helper"
grep -Fxq 'spec/native_macos_capture/support/capture_fixture.m' "$fixture"
echo 'objc_capture_view_offscreen'
echo "$REPORT"
exit "$RESULT"
SPEC
chmod +x clang crystal-alpha
export CRYSTAL_WORKERS=4
unset ACRYSTAL MACOS_MINIMUM
echo 'previous step' > "$GITHUB_STEP_SUMMARY"
# Keep stdout separate so reject checks the diagnostic on stderr.
run_capture() {
  bash "$capture" > capture-output
}
for FAIL_SOURCE in samples/cross_platform/macos_host/window_helper.m spec/native_macos_capture/support/capture_fixture.m; do
  export FAIL_SOURCE
  reject 7 'test-native-macos-capture failed with exit status 7' run_capture
done
unset FAIL_SOURCE
RESULT=3 REPORT='1 example, 1 failure' reject 3 'test-native-macos-capture failed with exit status 3' run_capture
grep -Fx '1 example, 1 failure' "$RUNNER_TEMP/test-native-macos-capture.log"
for REPORT in '' '0 examples, 0 failures' 'noise 1 example, 0 failures'; do
  reject 1 'No examples reported by test-native-macos-capture' run_capture
done
echo 'previous step' > expected-summary
diff expected-summary "$GITHUB_STEP_SUMMARY"
check_capture_report() {
  REPORT="$1" run_capture
  diff capture-output "$RUNNER_TEMP/test-native-macos-capture.log"
  echo "$1" >> expected-summary
  diff expected-summary "$GITHUB_STEP_SUMMARY"
}
check_capture_report '1 example, 0 failures'
cp crystal-alpha capture-compiler
MACOS_MINIMUM=26.0 ACRYSTAL="$RUNNER_TEMP/capture-compiler" check_capture_report '30 examples, 0 failures'
test -z "$(find "$RUNNER_TEMP" -name '*.o' -print -quit)"
echo "UI result guards pass"
