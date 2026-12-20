#!/usr/bin/env bash
# Build only the static collector needed by the simulator host. The release
# tarball includes configure, so there is no mutable submodule checkout.
set -euo pipefail
host=samples/cross_platform/ios_host
case ${1:-} in
build)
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
bash "$host/build_crystal_lib.sh" simulator
cp "$RUNNER_TEMP/gc-8.2.6/.libs/libgc.a" "$host/build/"
(cd "$host" && xcodegen generate)
xcodebuild build -project "$host/CrystalHIGHost.xcodeproj" -scheme CrystalHIGHost \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/inventory" \
  -configuration Debug ARCHS=arm64
app="$RUNNER_TEMP/inventory/Build/Products/Debug-iphonesimulator/CrystalHIGHost.app"
ditto -c -k --keepParent "$app" host.zip
exit
;;
light|dark|theme) mode=$1 ;;
*) echo 'Expected build, light, dark or theme' >&2; exit 2 ;;
esac
ditto -x -k host.zip .
app=CrystalHIGHost.app
device=$(xcrun simctl create NativeInventory 'iPhone 17')
trap 'xcrun simctl delete "$device"' EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
bundle=com.assetpipeline.hig.CrystalHIGHost
mkdir -p captures
if [[ $mode == theme ]]; then
  fonts="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents"
  cp samples/cross_platform/fonts/*.{woff2,txt} "$fonts/"
  for mode in dark light; do
    xcrun simctl ui "$device" appearance "$mode"
    for slug in system amber; do
      SIMCTL_CHILD_HIG_APPEARANCE="$mode" SIMCTL_CHILD_PROBE_FONTS="$fonts" \
        xcrun simctl launch "$device" "$bundle" -HIGSlug "$slug"
      sleep 6
      xcrun simctl io "$device" screenshot "captures/$slug-ios-$mode.png"
      xcrun simctl terminate "$device" "$bundle"
    done
  done
  exit
fi
# These are the public component studies plus the two standalone container
# examples. Interaction probes are not component pictures.
sed -n '/def self.build_focal(/,$p' "$host/hig_bridge.cr" |
  sed -n 's/^ *when "\([a-z0-9-]*\)".*/\1/p' |
  grep -E -v '^phase-03-' > "$RUNNER_TEMP/scenes"
printf '%s\n' phase-03-card-default phase-03-form-default >> "$RUNNER_TEMP/scenes"
failed=0
xcrun simctl ui "$device" appearance "$mode"
while read -r slug; do
  file="captures/$slug-ios-$mode.png"
  echo "$file"
  if SIMCTL_CHILD_HIG_APPEARANCE="$mode" xcrun simctl launch "$device" "$bundle" -HIGSlug "$slug"; then
    sleep 2
    if xcrun simctl io "$device" screenshot "$file" && xcrun simctl terminate "$device" "$bundle"; then
      continue
    fi
  fi
  if test -f "$file"; then mv "$file" "$RUNNER_TEMP/failed-$slug.png"; fi
  echo "::error::Failed to capture $slug $mode"
  failed=1
done < "$RUNNER_TEMP/scenes"
exit "$failed"
