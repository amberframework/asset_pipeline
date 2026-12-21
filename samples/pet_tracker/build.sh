#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
app=samples/pet_tracker
kit=swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit
case ${1:-} in
  mac|simulator) ;;
  *) echo "Expected mac or simulator" >&2; exit 1 ;;
esac
export TMPDIR=${TMPDIR:-${RUNNER_TEMP:-/tmp}}
RUNNER_TEMP=${RUNNER_TEMP:-$TMPDIR}
dest=${2:?Private build directory required}
mkdir -p "$dest"
bundle="$dest/PetTracker.app"
if [[ $1 == mac ]]; then
  triple=arm64-apple-macosx
  target=arm64-apple-macosx26.0
  sdk=macosx
  resources=$bundle/Contents/Resources
  bin=$bundle/Contents/MacOS
  plist=$bundle/Contents/Info.plist
  flags=(-Dmacos)
else
  triple=arm64-apple-ios-simulator
  target=arm64-apple-ios26.0-simulator
  sdk=iphonesimulator
  bin=$bundle
  resources=$bundle
  plist=$bundle/Info.plist
  flags=(-Dios)
fi
mkdir -p "$resources" "$bin"
cp "$app"/Art/*.woff2 samples/cross_platform/fonts/*.{woff2,txt} "$resources/"
cat > "$plist" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PetTracker</string>
<key>CFBundleName</key><string>Pet Tracker</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>org.amberframework.PetTracker</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>UILaunchScreen</key><dict/>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>NSHighResolutionCapable</key><true/>
<key>UIApplicationSupportsIndirectInputEvents</key><true/>
</dict></plist>
XML
mkdir -p "$dest/vectors"
cp "$app"/Art/*.svg "$dest/vectors"

link=$(crystal-alpha build "$app/bridge.cr" --release --cross-compile --target="$triple" "${flags[@]}" -o "$dest/pet")
ld -r -unexported_symbol _main "$dest/pet.o" -o "$dest/core.o"
if [[ $1 == mac ]];then
  gc="$(echo "$link" | tr ' ' '\n' | sed -n 's/^-L\(.*gc\/lib\)$/\1/p' | head -1)/libgc.a"
  cp "$dest"/vectors/*.svg "$resources/"
else
  gc="$RUNNER_TEMP/gc-8.2.6/.libs/libgc.a"
  arts="$dest/Art.xcassets"
  mkdir -p "$arts"
  echo '{"info":{"author":"xcode","version":1}}' > "$arts/Contents.json"
  for f in "$dest"/vectors/*.svg; do
    folder="$arts/$(basename "$f" .svg).imageset"
    mkdir -p "$folder"
    cp "$f" "$folder/art.svg"
    echo '{"images":[{"idiom":"universal","filename":"art.svg"}],"info":{"author":"xcode","version":1},"properties":{"preserves-vector-representation":true}}' > "$folder/Contents.json"
  done
  xcrun actool --compile "$resources" --platform iphonesimulator --minimum-deployment-target 26.0 --target-device iphone "$arts"
fi
platform=macos
if [[ $1 != mac ]];then platform=ios-simulator;fi
ruby scripts/build_native_bridge.rb --platform "$platform" --minimum-os 26.0 --output "$dest/objc"
sources=("$app"/*.swift)
if [[ ${3:-} == focus ]]; then sources+=(-D PET_FOCUS_SPEC spec/pet_tracker/focus.swift); fi
if [[ $1 != mac && ${3:-} == flicker ]]; then sources+=(-D PET_FLICKER_SPEC spec/pet_tracker/flicker.swift); fi
if [[ $1 == mac && ${3:-} == restart ]]; then
  # A command-line host can run without a WindowServer session.
  bin=$dest/probe
  mkdir -p "$bin"
  cp -R "$resources/." "$bin/"
  sources+=(-D PET_RESTART_SPEC spec/pet_tracker/restart.swift)
fi
kit_sources=()
while IFS= read -r file; do
  kit_sources+=("$file")
done < <(find "$kit" -name "*.swift" | sort)
swiftc -module-cache-path "$dest/modules" -j 3 -swift-version 5 -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" -target "$target" -module-name AssetPipelineSwiftKit -parse-as-library -whole-module-optimization -O "${kit_sources[@]}" "${sources[@]}" "$dest/core.o" "$gc" -Xlinker -force_load -Xlinker "$dest/objc/libasset_pipeline_bridge.a" -framework WebKit -framework AVFoundation -framework AVKit -framework MapKit -framework CoreLocation -framework Vision -framework ImageIO -framework UserNotifications -o "$bin/PetTracker"
if [[ $1 != mac ]];then codesign -s - -f "$bundle";fi
if [[ $1 == mac && ${3:-} == restart ]]; then
  export PET_TEST_HOME
  PET_TEST_HOME=$(mktemp -d "$TMPDIR/pet-restart.XXXXXX")
  for step in write edit remove verify; do
    CFFIXED_USER_HOME="$PET_TEST_HOME" HOME="$PET_TEST_HOME" "$bin/PetTracker" "$step"
  done
fi
