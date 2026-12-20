#!/usr/bin/env bash
# Exercise the release result checks without a compiler, browser or simulator.
set -euo pipefail
root=$PWD
RUNNER_TEMP=$(mktemp -d "${TMPDIR:-/tmp}/ui.XXXXXXXX")
export RUNNER_TEMP
trap 'rm -rf "$RUNNER_TEMP"' EXIT
export PATH="$RUNNER_TEMP:$PATH" GITHUB_STEP_SUMMARY="$RUNNER_TEMP/summary"
cd "$RUNNER_TEMP"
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
  if bash "$root/scripts/ci_ui_specs.sh" test-web > log 2>&1; then exit 1; fi
  grep -F 'No examples reported by test-web' log
done
if RESULT=2 REPORT='1 example, 1 failure' bash "$root/scripts/ci_ui_specs.sh" test-web; then exit 1; fi

# A failing comparison must fail the audit even if later comparisons pass.
export DEMO=demo
mkdir -p "$DEMO/macos/bin"
cat > "$DEMO/macos/bin/cascade" <<'HOST'
#!/bin/bash
test "$HIG_CAPTURE_2X" = 1 || exit 1
echo "$DEMO_SLUG" > "$HIG_SCREENSHOT_PATH"
HOST
cat > crystal <<'COMPILER'
#!/bin/bash
test "$2" = scripts/visual_diff.cr && cp compare "$4"
COMPILER
cat > compare <<'COMPARE'
#!/bin/bash
slug=$(cat "$4") || exit 1
echo "$slug" >> screens
[[ "$2" = "docs/initiative-cross-platform-ui/baselines/macos/$slug-light.png" && "$slug" != "$FAIL_SCREEN" ]]
COMPARE
cat > magick <<'MAGICK'
#!/bin/bash
if [[ "$4" = */tmp/audit/* && -n "$WRONG_SIZE" ]]; then echo 720x640; else echo 1440x1280; fi
MAGICK
chmod +x crystal compare magick "$DEMO/macos/bin/cascade"
bash "$root/scripts/ci_ui_audit.sh" macos
printf '%s\n' demo-sign-in demo-dashboard demo-detail demo-settings demo-tier-three > expected
diff expected screens
: > screens
if FAIL_SCREEN=demo-sign-in bash "$root/scripts/ci_ui_audit.sh" macos; then exit 1; fi
diff expected screens
if WRONG_SIZE=1 bash "$root/scripts/ci_ui_audit.sh" macos; then exit 1; fi
rm "$DEMO/macos/bin/cascade"
if bash "$root/scripts/ci_ui_audit.sh" macos; then exit 1; fi
echo "UI result guards pass"
