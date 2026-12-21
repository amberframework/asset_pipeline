#!/usr/bin/env bash
set -euo pipefail
target=test-native-macos-capture
scratch=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/capture.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
log="${RUNNER_TEMP:-$scratch}/$target.log"
minimum=${MACOS_MINIMUM:-14.0}
window_helper_o="$scratch/window_helper.o"
capture_fixture_o="$scratch/capture_fixture.o"

# The spec declares its Apple frameworks. MainThread uses libSystem and
# needs the default execution context to stay on one scheduler.
run_capture_specs() {
  clang -c samples/cross_platform/macos_host/window_helper.m -o "$window_helper_o" \
    -fno-objc-arc -mmacosx-version-min="$minimum" &&
  clang -c spec/native_macos_capture/support/capture_fixture.m -o "$capture_fixture_o" \
    -fno-objc-arc -mmacosx-version-min="$minimum" &&
  env -u CRYSTAL_WORKERS MACOSX_DEPLOYMENT_TARGET="$minimum" "${ACRYSTAL:-crystal-alpha}" \
    spec spec/native_macos_capture/ -Dmacos --verbose --link-flags="$window_helper_o $capture_fixture_o"
}

run_capture_specs 2>&1 | tee "$log" || {
  status=$?
  echo "$target failed with exit status $status" >&2
  exit "$status"
}
if ! grep -E '^[1-9][0-9]* examples?,' "$log" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"; then
  echo "No examples reported by $target" >&2
  exit 1
fi
