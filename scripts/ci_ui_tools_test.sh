#!/usr/bin/env bash
# Exercise both archive formats with real checksums, offline.
set -euo pipefail
installer="$PWD/scripts/ci_ui_tools.sh"
RUNNER_TEMP=$(mktemp -d "${TMPDIR:-/tmp}/ui-tools.XXXXXXXX")
export RUNNER_TEMP
trap 'rm -rf "$RUNNER_TEMP"' EXIT
export PATH="$RUNNER_TEMP:$PATH" GITHUB_PATH="$RUNNER_TEMP/path"
cd "$RUNNER_TEMP"
cat > curl <<'CURL'
#!/bin/bash
set -eu
while [[ "$1" != -o ]]; do shift; done
cp "$RUNNER_TEMP/${3##*/}" "$2"
CURL
chmod +x curl
bundle=ImageMagick-7.1.2-38-portable-Q16-HDRI-macos-arm64
mkdir -p xcodegen/bin "$bundle/bin" usr/local/lib
printf '#!/bin/bash\necho "Version: 2.49.1"\n' > xcodegen/bin/xcodegen
cat > "$bundle/bin/magick" <<'MAGICK'
#!/bin/bash
echo "Version: ImageMagick 7.1.2-38 Q16-HDRI"
MAGICK
chmod +x xcodegen/bin/xcodegen "$bundle/bin/magick"
for tool in ffmpeg ffprobe; do
  printf '#!/bin/bash\necho "%s version 6.0 fixture"\n' "$tool" > "$tool-darwin-arm64"
done
touch usr/local/lib/libomp.dylib
zip -qr xcodegen.zip xcodegen
tar cJf "$bundle.tar.xz" "$bundle"
tar czf openmp-19.1.5-darwin20-Release.tar.gz usr
digest() { shasum -a 256 "$1" | cut -d' ' -f1; }
sed -E "/xcodegen_sha=/s/[a-f0-9]{64}/$(digest xcodegen.zip)/
        /ffmpeg-darwin-arm64/s/[a-f0-9]{64}/$(digest ffmpeg-darwin-arm64)/
        /ffprobe-darwin-arm64/s/[a-f0-9]{64}/$(digest ffprobe-darwin-arm64)/
        /magick_sha=/s/[a-f0-9]{64}/$(digest "$bundle.tar.xz")/
        /openmp_sha=/s/[a-f0-9]{64}/$(digest openmp-*.tar.gz)/" "$installer" > install
reject() {
  local status=0
  : > "$GITHUB_PATH"
  bash install "$1" > log 2>&1 || status=$?
  test "$status" = 1
  grep -Fx "$2" log
  test ! -s "$GITHUB_PATH"
  test -z "$(find ui-tool.* -mindepth 1 -type d -print -quit)"
}
reject '' 'Expected xcodegen, ffmpeg or imagemagick'
reject unknown 'Expected xcodegen, ffmpeg or imagemagick'
for archive in xcodegen.zip "$bundle.tar.xz" openmp-*.tar.gz ff*-darwin-arm64; do
  tool=imagemagick
  if [[ "$archive" = xcodegen.zip ]]; then tool=xcodegen; fi
  if [[ "$archive" = ff* ]]; then tool=ffmpeg; fi
  cp "$archive" original
  printf x | dd of="$archive" bs=1 count=1 conv=notrunc 2>/dev/null
  reject "$tool" "Checksum mismatch for $archive"
  mv original "$archive"
done
for tool in xcodegen imagemagick ffmpeg; do
  : > "$GITHUB_PATH"
  bash install "$tool"
  test -d "$(cat "$GITHUB_PATH")"
done
echo "UI tool installer guards pass"
