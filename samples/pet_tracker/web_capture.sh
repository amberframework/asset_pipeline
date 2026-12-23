#!/usr/bin/env bash
# Capture the exported web renderer's own markup and styles, including local
# font and icon resources. No screenshots or page changes are injected.
set -euo pipefail
root=$PWD
html=$root/pet-html
output=$root/pet-web
mkdir -p "$output"
bash samples/pet_tracker/web.sh "$html"
profile="$(mktemp -d "$RUNNER_TEMP/pet-browser.XXXXXX")"
# Serve the same asset root as a deployed site. file:// resolves /assets
# against the machine's filesystem root instead of the exported directory.
python3 -u -c '
import http.server, os, sys
os.chdir(sys.argv[1])
with http.server.ThreadingHTTPServer(("127.0.0.1", 0), http.server.SimpleHTTPRequestHandler) as server:
    print("http://127.0.0.1:%d" % server.server_port)
    server.serve_forever()
' "$html" > "$profile/url" &
server=$!
trap 'kill "$server" 2>/dev/null || true; rm -rf "$profile"' EXIT
for _ in {1..100}; do
  [[ -s "$profile/url" ]] && break
  sleep 0.05
done
read -r url < "$profile/url"
for mode in light dark;do
  flags=()
  suffix=
  if [[ $mode = dark ]]; then flags+=(--force-dark-mode); suffix=-dark; fi
  for chapter in 01-empty 02-add-pet 03-list 04-detail-edit 05a-remove-confirm 05b-remove-after 06-full-form 07a-signin 07b-loading;do
    file=$output/$chapter-web$suffix.png
    google-chrome --headless --user-data-dir="$profile" --no-first-run --disable-background-networking \
      --disable-sync --disable-gpu --hide-scrollbars --virtual-time-budget=1000 \
      --window-size=1280,820 --force-device-scale-factor=2 "${flags[@]}" --screenshot="$file" \
      "$url/${chapter%%-*}.html" 2>"$RUNNER_TEMP/browser.log"
    test -s "$file"
  done
done
