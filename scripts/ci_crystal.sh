#!/usr/bin/env bash
# Core also exercises the minimum version declared by shard.yml.
set -euo pipefail
current=1.22.3
version=${1:-$current}
case "${RUNNER_OS:-}" in
  Linux) platform=linux-x86_64-bundled ;;
  macOS) platform=darwin-universal ;;
  *) echo "Unsupported Crystal platform: ${RUNNER_OS:-}" >&2; exit 1 ;;
esac
case "$RUNNER_OS-$version" in
  Linux-1.19.0) sha=ad56c419748b9b289aff61e17c44ff56aebebb14c4798ea0592ebe0ae30a4845 ;;
  Linux-"$current") sha=140302ecb6316b6202895caf3a4764810a0d60b0ca2d81c8156891171dc2ff60 ;;
  macOS-1.19.0) sha=08c5a11924b300669cca70f2f33cd7fc4f895e70c79d87da2396ce399e322bf7 ;;
  macOS-"$current") sha=a37341e3caca06790bd89447e0c264d9f0d9824e0eae050e35bdebb027796433 ;;
  *) echo "No Crystal checksum for $RUNNER_OS $version" >&2; exit 1 ;;
esac

file="crystal-$version-1-$platform.tar.gz"
archive="$RUNNER_TEMP/$file"
curl -fsSL --retry 3 -o "$archive" "https://github.com/crystal-lang/crystal/releases/download/$version/$file"
if ! echo "$sha  $archive" | shasum -a 256 -c -; then
  echo "Crystal checksum mismatch for $file" >&2
  exit 1
fi
tar -xzf "$archive" -C "$RUNNER_TEMP"
root="$RUNNER_TEMP/crystal-$version-1"
# Darwin ships shards in embedded/bin. GitHub prepends each line in order.
export PATH="$root/bin:$root/embedded/bin:$PATH"
if [[ ! -x "$root/bin/crystal" ]]; then
  echo "Verified archive $file is missing crystal" >&2
  exit 1
fi
if [[ ! -x "$root/bin/shards" && ! -x "$root/embedded/bin/shards" ]]; then
  echo "Verified archive $file is missing shards" >&2
  exit 1
fi
crystal --version | grep -F "Crystal $version "
shards --version
if [[ -d "$root/embedded/bin" ]]; then echo "$root/embedded/bin" >> "$GITHUB_PATH"; fi
echo "$root/bin" >> "$GITHUB_PATH"
