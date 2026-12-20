#!/usr/bin/env bash
# Run from the repository root. A failed layout exits 1 after the last scene.
set -euo pipefail
demo="$PWD/samples/initiative-cross-platform-ui-demo"
audit="$demo/audit"
out=$(mktemp -d "${TMPDIR:?}/cascade-layout.XXXXXX")
swiftc -parse-as-library "$audit"/{Bounds,BoundsSpec}.swift -o "$out/bounds"
"$out/bounds"
swiftc -parse-as-library -whole-module-optimization -emit-object \
  "$audit"/{Bounds,NativeLayout,MacLayout}.swift -o "$out/layout.o"
# Reuse the app's bridge archives and frameworks, and keep the binary
# separate so this test can never install itself as the interactive app.
export CRYSTAL_PATH="$PWD/lib:$(crystal-alpha env CRYSTAL_PATH)"
make -C "$demo" macos-build MACOS_SRC="$demo/macos/layout.cr" \
  MACOS_BIN="$out/check" WIN_HELPER="$out/layout.o" CODESIGN_IDENTITY=-
"$out/check"
