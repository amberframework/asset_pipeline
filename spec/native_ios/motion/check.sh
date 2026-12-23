#!/usr/bin/env bash
set -euo pipefail
folder=$(mktemp -d "${TMPDIR:?}/phone-timing.XXXXXX")
app="$folder/Timing.app"
mkdir "$app"
kit=swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit
xcrun swiftc -parse-as-library -target arm64-apple-ios16.0-simulator \
  -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -j 3 -module-name AssetPipelineSwiftKit \
  $(find "$kit" -name '*.swift') spec/native_ios/motion/PhoneTiming.swift -o "$app/Timing"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.amberframework.Timing</string>
<key>CFBundleName</key><string>Timing</string>
<key>CFBundleExecutable</key><string>Timing</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST
device=$(xcrun simctl create PhoneTiming 'iPhone 17')
trap 'xcrun simctl delete "$device"' EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
bundle=org.amberframework.Timing
xcrun simctl launch "$device" "$bundle"
report="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents/timing.txt"
for ((i=0; i<90; i++)); do
  if [[ -f "$report" ]]; then break; fi
  sleep 1
done
cat "$report"
grep -q '^PASS$' "$report"
