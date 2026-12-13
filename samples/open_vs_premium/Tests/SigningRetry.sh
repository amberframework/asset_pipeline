#!/bin/sh
# Run from the sample directory. Keep the developer's app out of the failure test.
set -eu
work=$(mktemp -d "$PWD/.signing-retry.XXXXXX")
trap 'rm -rf "$work"' EXIT
export PATH="$work:$PATH"
export trace="$work/trace"
cat > "$work/codesign" <<'SCRIPT'
#!/bin/sh
set -eu
echo "$1" >> "$trace"
if [ "$1" = "$fail_at" ]; then
    test -x "$bundle/Contents/MacOS/TrailPack"
    echo "Injected $1 failure after linking" >&2
    exit 42
fi
exec /usr/bin/codesign "$@"
SCRIPT
chmod +x "$work/codesign"

for phase in --force --verify; do
    # Keep checkout spaces out of Make's target list. The wrapper uses the absolute path.
    relative_bundle="${work##*/}/$phase.app"
    export bundle="$PWD/$relative_bundle"
    binary="$bundle/Contents/MacOS/TrailPack"
    test ! -e "$binary"
    export fail_at="$phase"
    if make build BUNDLE="$relative_bundle" > "$work/failure" 2>&1; then
        echo "Build accepted a failed $phase" >&2
        exit 1
    fi
    cat "$work/failure"
    grep -q "Injected $phase failure after linking" "$work/failure"
    test ! -e "$binary"

    export fail_at=''
    : > "$trace"
    make build BUNDLE="$relative_bundle"
    test -x "$binary"
    /usr/bin/codesign --verify --strict "$bundle"
    printf '%s\n' --force --verify | cmp - "$trace"
    echo "PASS $phase failure removed the binary and unchanged retry signed and verified it"
done
