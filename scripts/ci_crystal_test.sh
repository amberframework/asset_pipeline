#!/usr/bin/env bash
# Exercise the actual installer offline. A different tool on PATH must
# never cover a missing executable in the verified archive.
set -euo pipefail
RUNNER_TEMP=$(mktemp -d "${TMPDIR:-/tmp}/installer.XXXXXXXX")
export RUNNER_TEMP
trap 'rm -rf "$RUNNER_TEMP"' EXIT
export GITHUB_PATH="$RUNNER_TEMP/path"
mkdir "$RUNNER_TEMP/bin"
export PATH="$RUNNER_TEMP/bin:$PATH"
cat > "$RUNNER_TEMP/bin/curl" <<'CURL'
#!/bin/bash
set -eu
while [[ "$1" != -o ]]; do shift; done
test "$3" = "https://github.com/crystal-lang/crystal/releases/download/$VERSION/$ARCHIVE"
cp "$RUNNER_TEMP/fixture" "$2"
CURL
chmod +x "$RUNNER_TEMP/bin/curl"

pack() {
  tar czf "$RUNNER_TEMP/fixture" -C "$RUNNER_TEMP/source" .
  digest=$(shasum -a 256 "$RUNNER_TEMP/fixture" | cut -d' ' -f1)
  sed -E "s/[a-f0-9]{64}/$digest/g" scripts/ci_crystal.sh > "$RUNNER_TEMP/install"
  : > "$GITHUB_PATH"
}
reject() {
  local diagnostic=$1 status=0
  shift
  : > "$GITHUB_PATH"
  bash "$RUNNER_TEMP/install" "$@" > "$RUNNER_TEMP/log" 2>&1 || status=$?
  test "$status" = 1
  grep -Fx "$diagnostic" "$RUNNER_TEMP/log"
  test ! -s "$GITHUB_PATH"
}

accept() {
  export RUNNER_OS=$1 VERSION=${2:-1.22.3} ARCHIVE
  shift
  rm -rf "$RUNNER_TEMP/source"
  root="$RUNNER_TEMP/crystal-$VERSION-1"
  source="$RUNNER_TEMP/source/crystal-$VERSION-1"
  mkdir -p "$source/bin"
  printf '#!/bin/sh\necho "Crystal %s (fixture)"\n' "$VERSION" > "$source/bin/crystal"
  chmod +x "$source/bin/crystal"
  : > "$RUNNER_TEMP/expected"
  if [[ "$RUNNER_OS" = macOS ]]; then
    ARCHIVE="crystal-$VERSION-1-darwin-universal.tar.gz"
    mkdir -p "$source/embedded/bin"
    cp "$source/bin/crystal" "$source/embedded/bin/shards"
    echo "$root/embedded/bin" >> "$RUNNER_TEMP/expected"
  else
    ARCHIVE="crystal-$VERSION-1-linux-x86_64-bundled.tar.gz"
    cp "$source/bin/crystal" "$source/bin/shards"
  fi
  echo "$root/bin" >> "$RUNNER_TEMP/expected"
  pack
  bash "$RUNNER_TEMP/install" "$@"
  diff "$RUNNER_TEMP/expected" "$GITHUB_PATH"
  rm -rf "$root"
}

for RUNNER_OS in Linux macOS; do
  accept "$RUNNER_OS" 1.19.0
  accept "$RUNNER_OS" 1.22.3
  for unsupported in 1.18.9 1.22.4; do
    reject "No Crystal checksum for $RUNNER_OS $unsupported" "$unsupported"
  done
done
unset RUNNER_OS
reject 'Unsupported Crystal platform: '
RUNNER_OS=Windows reject 'Unsupported Crystal platform: Windows'

# Omitting the version selects the current release.
accept Linux
cp "$source/bin/"* "$RUNNER_TEMP/bin/"
printf x >> "$RUNNER_TEMP/fixture"
reject "Crystal checksum mismatch for crystal-1.22.3-1-linux-x86_64-bundled.tar.gz"
test ! -d "$root"
for tool in shards crystal; do
  rm "$source/bin/$tool"
  pack
  reject "Verified archive crystal-1.22.3-1-linux-x86_64-bundled.tar.gz is missing $tool"
  rm -rf "$root"
  cp "$RUNNER_TEMP/bin/$tool" "$source/bin/$tool"
done
echo "Crystal installer guards pass"
