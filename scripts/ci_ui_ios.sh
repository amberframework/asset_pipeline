#!/usr/bin/env bash
# Build only the static collector needed by CascadeDemo. The release
# tarball includes configure, so there is no mutable submodule checkout.
set -euo pipefail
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
mkdir -p "$DEMO/ios/build"
cp "$RUNNER_TEMP/gc-8.2.6/.libs/libgc.a" "$DEMO/ios/build/"
make -C "$DEMO" ios-xcodeproj
xcodebuild build -project "$DEMO/ios/CascadeDemo.xcodeproj" -scheme CascadeDemo \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/cascade" \
  -configuration Debug ARCHS=arm64
# Keep the executable bit and the bundle layout across artifact transfer.
tar cf CascadeDemo.tar -C "$RUNNER_TEMP/cascade/Build/Products/Debug-iphonesimulator" CascadeDemo.app
xcodebuild build-for-testing -project "$DEMO/ios/CascadeDemo.xcodeproj" -scheme CascadeDemo \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/cascade" \
  -configuration Debug ARCHS=arm64
tar rf CascadeDemo.tar -C "$RUNNER_TEMP/cascade/Build" Products
