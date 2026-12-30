#!/usr/bin/env bash
# Run from the repository root with the locked dependencies installed.
set -euo pipefail
demo="$PWD/samples/initiative-cross-platform-ui-demo"
out=${1:?Expected an absolute build directory}
mkdir -p "$out"
swiftc -parse-as-library "$demo"/record/{Story,StorySpec}.swift -o "$out/story-spec"
"$out/story-spec"
swiftc -parse-as-library -whole-module-optimization -emit-object \
  "$demo"/record/{Story,MacRecorder}.swift -o "$out/movie.o"
swiftc -parse-as-library -emit-library -static -module-name AssetPipelineSwiftKit \
  -target arm64-apple-macosx13.0 -j 3 -o "$out/kit.a" \
  $(find swift/AssetPipelineSwiftKit/Sources -name '*.swift')
export CRYSTAL_PATH="$PWD/lib:$(crystal-alpha env CRYSTAL_PATH)"
make -f "$demo/Makefile" PROJECT_DIR="$demo" macos-build MACOS_SRC="$demo/macos/record.cr" \
  MACOS_BIN="$out/movie" WIN_HELPER="$out/movie.o" SWIFTKIT_LIB="$out/kit.a" CODESIGN_IDENTITY=-
