#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:?Output directory required}
mkdir -p "$out/assets"
cp public/icons/ap-icons.svg "$out/assets/"
cp samples/pet_tracker/Art/*.{woff2,svg} samples/cross_platform/fonts/*.{woff2,txt} "$out/"
"${CRYSTAL:-crystal-alpha}" run samples/pet_tracker/web.cr -- "$out"
