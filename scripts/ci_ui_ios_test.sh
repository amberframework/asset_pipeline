#!/usr/bin/env bash
# Run the simulator build offline with real archive verification and extraction.
set -euo pipefail
build="$PWD/scripts/ci_ui_ios.sh"
RUNNER_TEMP=$(mktemp -d "${TMPDIR:-/tmp}/ui-ios.XXXXXXXX")
export RUNNER_TEMP
trap 'rm -rf "$RUNNER_TEMP"' EXIT
cd "$RUNNER_TEMP"
export PATH="$RUNNER_TEMP:$PATH" DEMO="$RUNNER_TEMP/demo"

mkdir -p source/gc-8.2.6
printf '#!/bin/bash\nmkdir .libs && echo fixture > .libs/libgc.a\n' > source/gc-8.2.6/configure
chmod +x source/gc-8.2.6/configure
archive=gc-8.2.6.tar.gz
tar czf "$archive" -C source gc-8.2.6
digest=$(shasum -a 256 "$archive" | cut -d' ' -f1)
sed -E "s/[a-f0-9]{64}/$digest/" "$build" > build

cat > curl <<'CURL'
#!/bin/bash
set -eu
while [[ "$1" != -o ]]; do shift; done
cp "${3##*/}" "$2"
CURL
cat > tar <<'TAR'
#!/bin/bash
echo "$*" >> "$RUNNER_TEMP/tar-log"
exec /usr/bin/tar "$@"
TAR
printf '#!/bin/bash\nexit 0\n' > xcrun
cp xcrun make
printf '#!/bin/bash\nmkdir -p cascade/Build/Products/Debug-iphonesimulator/CascadeDemo.app\n' > xcodebuild
chmod +x curl tar xcrun make xcodebuild

bash build
grep -Fx 'xzf gc.tar.gz' tar-log
test -s "$DEMO/ios/build/libgc.a"
test -s CascadeDemo.tar

# An invalid gzip header could also make tar fail. Prove tar never ran.
: > tar-log
printf x | dd of="$archive" bs=1 count=1 conv=notrunc 2>/dev/null
status=0
bash build > log 2>&1 || status=$?
test "$status" = 1
grep -Fx 'gc.tar.gz: FAILED' log
test ! -s tar-log
echo "iOS collector checksum guards pass"
