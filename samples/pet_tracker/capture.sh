#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out=$PWD/pet-results
bundle=org.amberframework.PetTracker
mkdir -p "$out"
if [[ ${1:-all} = build || ${1:-all} = all ]]; then
(
  cd "$RUNNER_TEMP"
  curl -fsSL --retry 3 -o gc.tar.gz https://github.com/ivmai/bdwgc/releases/download/v8.2.6/gc-8.2.6.tar.gz
  echo "b9183fe49d4c44c7327992f626f8eaa1d8b14de140f243edb1c9dcff7719a7fc  gc.tar.gz" | shasum -a 256 -c -
  tar xzf gc.tar.gz
  cd gc-8.2.6
  sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
  # Cross-compilation skips the configure script's runtime probe for Clang atomics.
  CC="clang -target arm64-apple-ios26.0-simulator -isysroot $sdk" \
    ./configure --host=aarch64-apple-darwin --enable-static --disable-shared \
      --disable-docs --enable-large-config --enable-threads=posix --with-libatomic-ops=none
  make -j3 libgc.la
)
bash samples/pet_tracker/build.sh simulator "$RUNNER_TEMP/phone" focus
bash samples/pet_tracker/build.sh mac "$RUNNER_TEMP/mac" focus
[[ ${1:-all} != build ]] || exit 0
fi
if [[ ${1:-all} = film ]];then
  device=$(cat "$RUNNER_TEMP/pet-device")
  bash samples/pet_tracker/film.sh "$device" "$RUNNER_TEMP/mac/PetTracker.app/Contents/MacOS/PetTracker" "$out" profile
  bash samples/pet_tracker/film.sh "$device" "$RUNNER_TEMP/mac/PetTracker.app/Contents/MacOS/PetTracker" "$out"
  exit 0
fi
device=$(xcrun simctl create PetTrackerProof 'iPhone 17')
echo "$device" > "$RUNNER_TEMP/pet-device"
trap 'xcrun simctl delete "$device"' EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$RUNNER_TEMP/phone/PetTracker.app"
bash spec/pet_tracker/focus.sh "$device" "$RUNNER_TEMP/mac/PetTracker.app/Contents/MacOS/PetTracker" "$out/focus"
xcrun simctl terminate "$device" "$bundle" || true
data="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents"
SIMCTL_CHILD_PET_CAPTURE=1 xcrun simctl launch --stderr="$RUNNER_TEMP/phone.err" "$device" "$bundle"
for ((i=0;i<150;i++));do
  [[ ! -f "$data/finished" && ! -f "$data/failure.txt" ]] || break
  sleep 1
done
cp -R "$data/." "$out/"
if [[ ! -f "$data/finished" ]];then
  grep -Ei "fatal error|exception|unsatisfiable|assertion|constraint|invalid" "$RUNNER_TEMP/phone.err" | head -15 |cut -c1-240 || true
  cat "$data/failure.txt" >&2 || echo "Timed out waiting for iPhone geometry" >&2
  head "$out/iphone-issues.txt" >&2 || true
  tail -25 "$RUNNER_TEMP/phone.err" | cut -c1-240 || true
  exit 1
fi
ruby samples/pet_tracker/geometry.rb "$out" iphone
if [[ ${1:-all} = capture ]];then trap - EXIT; exit 0; fi
bash samples/pet_tracker/film.sh "$device" "$RUNNER_TEMP/mac/PetTracker.app/Contents/MacOS/PetTracker" "$out"
