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
bash "$root/scripts/ci_ui_specs.sh" test-web
grep -Fx "$REPORT" "$GITHUB_STEP_SUMMARY"
for REPORT in '' '0 examples, 0 failures, 0 errors, 0 pending'; do
  reject 1 'No examples reported by test-web' bash "$root/scripts/ci_ui_specs.sh" test-web
done
RESULT=2 REPORT='1 example, 1 failure' reject 2 'test-web failed with exit status 2' \
  bash "$root/scripts/ci_ui_specs.sh" test-web

audit="$root/scripts/ci_ui_audit.sh"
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
printf '#!/bin/bash\necho "$2" >> scans\n' > scan-page
cat > compare <<'COMPARE'
#!/bin/bash
slug=$(cat "$4") || exit 1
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
export SURFACE=macos SIZE=1440x1280
check_screens macos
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

# The simulator can still show only its status bar after launch.
cat > xcrun <<'SIMULATOR'
#!/bin/bash
case "$2" in
  create) test "$4" = 'iPhone 17' && echo device ;;
  launch) echo "$6" > launched; echo 0 > attempts ;;
  io)
    count=$(($(cat attempts) + 1))
    echo "$count" > attempts
    if (( count < READY_AT )); then echo blank; else cat launched; fi > "$5"
    ;;
  terminate) test "$(cat attempts)" = "$READY_AT" ;;
esac
SIMULATOR
printf '#!/bin/bash\nexit 0\n' > sleep
cp sleep tar
chmod +x xcrun sleep tar
export SURFACE=ios SIZE=1206x2622
READY_AT=1 check_screens ios
READY_AT=5 check_screens ios
: > screens
READY_AT=6 reject 1 'No iOS content for demo-sign-in after 5 captures' bash "$audit" ios
test "$(cat attempts)" = 5
test ! -s screens
echo "UI result guards pass"
