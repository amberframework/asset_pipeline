#!/usr/bin/env bash
# Exercise the actual installer offline. A different tool on PATH must
# never cover a missing executable in the verified archive.
set -euo pipefail
RUNNER_TEMP=$(mktemp -d "${TMPDIR:-/tmp}/installer.XXXXXXXX")
export RUNNER_TEMP
trap 'rm -rf "$RUNNER_TEMP"' EXIT
export GITHUB_PATH="$RUNNER_TEMP/path"
export RUNNER_OS=Linux
mkdir "$RUNNER_TEMP/bin"
export PATH="$RUNNER_TEMP/bin:$PATH"
cat > "$RUNNER_TEMP/bin/curl" <<'CURL'
#!/bin/bash
while [[ "$1" != -o ]]; do shift; done
cp "$RUNNER_TEMP/fixture" "$2"
CURL
chmod +x "$RUNNER_TEMP/bin/curl"

# Test at the current version, with only its digest replaced by the fixture's.
root="$RUNNER_TEMP/source/crystal-1.22.3-1/bin"
mkdir -p "$root"
echo '#!/bin/sh' > "$root/crystal"
echo 'echo "Crystal 1.22.3 (fixture)"' >> "$root/crystal"
chmod +x "$root/crystal"
cp "$root/crystal" "$root/shards"
cp "$root/"* "$RUNNER_TEMP/bin/"
pack() {
  tar czf "$RUNNER_TEMP/fixture" -C "$RUNNER_TEMP/source" .
  digest=$(shasum -a 256 "$RUNNER_TEMP/fixture" | cut -d' ' -f1)
  sed -E "s/[a-f0-9]{64}/$digest/g" scripts/ci_crystal.sh > "$RUNNER_TEMP/install"
  : > "$GITHUB_PATH"
}
reject() {
  if bash "$RUNNER_TEMP/install" > "$RUNNER_TEMP/log" 2>&1; then
    echo "Installer accepted $1" >&2
    exit 1
  fi
  grep -F "$1" "$RUNNER_TEMP/log"
  test ! -s "$GITHUB_PATH"
}
pack
printf x >> "$RUNNER_TEMP/fixture"
reject "checksum mismatch"
test ! -d "$RUNNER_TEMP/crystal-1.22.3-1"
pack
bash "$RUNNER_TEMP/install"
grep -Fx "$RUNNER_TEMP/crystal-1.22.3-1/bin" "$GITHUB_PATH"
for tool in shards crystal; do
  rm "$root/$tool"
  rm -rf "$RUNNER_TEMP/crystal-1.22.3-1"
  pack
  reject "missing $tool"
  cp "$RUNNER_TEMP/bin/$tool" "$root/$tool"
done
echo "Crystal installer guards pass"
