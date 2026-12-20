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
for mode in light dark;do
  flags=()
  suffix=
  if [[ $mode = dark ]]; then flags+=(--force-dark-mode); suffix=-dark; fi
  for chapter in 01-empty 02-add-pet 03-list 04-detail-edit 05a-remove-confirm 05b-remove-after 06-full-form 07a-signin 07b-loading;do
    file=$output/$chapter-web$suffix.png
    google-chrome --headless --user-data-dir="$profile" --no-first-run --disable-background-networking \
      --disable-sync --disable-gpu --hide-scrollbars --virtual-time-budget=1000 --allow-file-access-from-files \
      --window-size=1280,820 --force-device-scale-factor=2 "${flags[@]}" --screenshot="$file" \
      "file://$html/${chapter%%-*}.html" 2>"$RUNNER_TEMP/browser.log"
    test -s "$file"
  done
done
