#!/usr/bin/env bash
# Install official macOS release archives in a fresh directory for this job.
set -euo pipefail
root=$(mktemp -d "$RUNNER_TEMP/ui-tool.XXXXXXXX")
download() {
  local url=$1 sha=$2 file=${1##*/}
  curl -fsSL --retry 3 -o "$root/$file" "$url"
  if ! echo "$sha  $root/$file" | shasum -a 256 -c -; then
    echo "Checksum mismatch for $file" >&2
    exit 1
  fi
}

case "${1:-}" in
  xcodegen)
    version=2.49.1
    xcodegen_sha=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
    download "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip" "$xcodegen_sha"
    unzip -q "$root/xcodegen.zip" -d "$root"
    bin="$root/xcodegen/bin"
    "$bin/xcodegen" --version | grep -Fx "Version: $version"
    ;;
  ffmpeg)
    # The b6.1.1 release packages version 6.0 on Apple silicon.
    version=6.0
    base="https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1"
    download "$base/ffmpeg-darwin-arm64" a90e3db6a3fd35f6074b013f948b1aa45b31c6375489d39e572bea3f18336584
    download "$base/ffprobe-darwin-arm64" bb2db6f5d8cef919da12fbf592119a987202a8c060a886f3cab091f9cab90b64
    bin="$root"
    for tool in ffmpeg ffprobe; do
      mv "$root/$tool-darwin-arm64" "$bin/$tool"
      chmod +x "$bin/$tool"
      "$bin/$tool" -version | grep -F "$tool version $version "
    done
    ;;
  imagemagick)
    version=7.1.2-38
    bundle="ImageMagick-$version-portable-Q16-HDRI-macos-arm64"
    magick_sha=e7bcde9fc52c46c9e18880a0ce57b00d5970b54ad5190d2725fcab338b7038b5
    download "https://github.com/ImageMagick/ImageMagick/releases/download/$version/$bundle.tar.xz" "$magick_sha"
    # The portable binary links Homebrew's libomp. Supply a verified runtime
    # only to magick, even on a runner with a different libomp installed.
    openmp=openmp-19.1.5-darwin20-Release.tar.gz
    openmp_sha=b5cb9ea68b217f165f84e0d1aef115b11524ba5513c14517da52fc40e61ef4ea
    download "https://mac.r-project.org/openmp/$openmp" "$openmp_sha"
    tar xf "$root/$openmp" -C "$root" usr/local/lib/libomp.dylib
    tar xf "$root/$bundle.tar.xz" -C "$root"
    bin="$root/bin"
    mkdir "$bin"
    cat > "$bin/magick" <<EOF
#!/bin/bash
export DYLD_LIBRARY_PATH="$root/usr/local/lib"
exec "$root/$bundle/bin/magick" "\$@"
EOF
    chmod +x "$bin/magick"
    "$bin/magick" -version | grep -F "Version: ImageMagick $version "
    ;;
  *) echo "Expected xcodegen, ffmpeg or imagemagick" >&2; exit 1 ;;
esac
echo "$bin" >> "$GITHUB_PATH"
