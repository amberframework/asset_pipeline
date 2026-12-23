#!/bin/bash
set -u
export DEVELOPER_DIR=${DEVELOPER_DIR:-$(xcode-select -p | grep -q Xcode && xcode-select -p || echo /Applications/Xcode.app/Contents/Developer)}
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path); P=$DEVELOPER_DIR/Platforms/iPhoneSimulator.platform/Developer
D=samples/initiative-cross-platform-ui-demo/ios/UnitTests; mkdir -p tmp/new.app
xcrun swiftc -j2 -parse-as-library -target arm64-apple-ios17.0-simulator -sdk $sdk -Onone -module-name CardApp $(find swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit -name '*.swift') quick/Host.swift $D/CascadeCardTests.swift $D/CascadePromptTests.swift \
  -F $P/Library/Frameworks -I $P/usr/lib -L $P/usr/lib -framework XCTest -Xlinker -export_dynamic -o tmp/new.app/CardApp 2>&1 | grep -E 'error|Undefined|symbol' | head -20
cat > tmp/new.app/Info.plist <<X
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>probe.card</string><key>CFBundleExecutable</key><string>CardApp</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string><key>UILaunchScreen</key><dict/><key>MinimumOSVersion</key><string>17.0</string></dict></plist>
X
dev=; trap '[ -n "$dev" ] && { xcrun simctl shutdown $dev; xcrun simctl delete $dev; }' EXIT; trap "exit 143" TERM INT HUP
dev=$(xcrun simctl create card-probe "iPhone 17"); xcrun simctl bootstatus $dev -b | tail -1; xcrun simctl install $dev tmp/new.app
for m in a b c d trace; do echo "== mode $m"; k=$m; [ $m = trace ] && { k=a; export SIMCTL_CHILD_CARD_TRACE=1; }
  SIMCTL_CHILD_CARD_MODE=$k SIMCTL_CHILD_DYLD_FRAMEWORK_PATH=$P/Library/Frameworks:$P/Library/PrivateFrameworks SIMCTL_CHILD_DYLD_LIBRARY_PATH=$P/usr/lib \
    perl -e 'alarm 240; exec @ARGV' xcrun simctl launch --console $dev probe.card 2>&1 | grep -E "FAIL|RUN|error|dyld|Fatal|START|LAYOUT|SIZE|OFFER|PLAIN"; done
