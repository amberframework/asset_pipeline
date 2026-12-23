#!/bin/bash
# Photograph five facades with and without the glass call on iOS 26.
set -u
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path); mkdir -p out; cp main.swift.txt Main.swift
for v in with without; do
  mkdir -p $v.app
  xcrun swiftc -parse-as-library -target arm64-apple-ios26.0-simulator -sdk $sdk -Onone -j2 -module-name GlassApp $(find $v -name '*.swift') Main.swift -o $v.app/GlassApp 2>&1 | grep -E 'error|Undefined|symbol' | head -20
  cat > $v.app/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>probe.glass.$v</string><key>CFBundleExecutable</key><string>GlassApp</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string><key>UILaunchScreen</key><dict/><key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array><key>MinimumOSVersion</key><string>26.0</string><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>
P
  ls -la $v.app/GlassApp || exit 1
done
ipad=$(xcrun simctl list devicetypes | sed -n 's/^\(iPad Pro 11-inch (M[0-9])\).*/\1/p' | tail -1)
dev=; trap '[ -n "$dev" ] && { xcrun simctl shutdown $dev; xcrun simctl delete $dev; }' EXIT; trap 'exit 143' TERM INT HUP
for kind in "iPhone 17" "$ipad"; do
  dev=$(xcrun simctl create glass-probe "$kind") || exit 1; xcrun simctl bootstatus $dev -b | tail -1
  xcrun simctl status_bar $dev override --time 9:41
  name=${kind%% *}
  for v in with without; do xcrun simctl install $dev $v.app
    for p in tab sheet popover toolbar split; do xcrun simctl launch $dev probe.glass.$v -place $p >/dev/null; sleep 5
      xcrun simctl io $dev screenshot out/$name-$p-$v.png >/dev/null 2>&1; xcrun simctl terminate $dev probe.glass.$v; done; done
  xcrun simctl shutdown $dev; xcrun simctl delete $dev; dev=
done
ls out
