#!/bin/sh
# Download one HIG picture from the private media repository with your own
# GitHub login, check its sha256 against images.sha256, and print the local
# path to open.
#
#   sh .claude/skills/apple-hig/fetch_image.sh buttons-roles-alert.png
#
# The pictures are Apple's, so the media repository is private. Without access
# to it, open the Apple page linked beside each picture in pages/.
#
# Images are cached under ${XDG_CACHE_HOME:-$HOME/.cache}/asset_pipeline-media/.
# A download whose sha256 differs from the list is deleted and the script
# exits 1. An unusable argument exits 2. No access exits 3.
# _build/pin_images.py sets MEDIA_COMMIT; edit neither by hand.
set -eu

MEDIA_REPOSITORY=amberframework/asset_pipeline-media
MEDIA_COMMIT=3e39e8285992fd6202c6699a3380d21c32a9552f
IMAGE_PATH=.claude/skills/apple-hig/images

if [ "$#" -ne 1 ]; then
  echo "usage: fetch_image.sh <image name>" >&2
  exit 2
fi

name=${1##*/}
case "$name" in
  "" | *[!A-Za-z0-9_.@-]*)
    echo "fetch_image: not an image name: $1" >&2
    exit 2
    ;;
esac

skill_dir=$(cd "$(dirname "$0")" && pwd)
expected=$(awk -v name="$name" '$2 == name { print $1; exit }' "$skill_dir/images.sha256")
if [ -z "$expected" ]; then
  echo "fetch_image: $name is not in images.sha256" >&2
  exit 2
fi

sha256_of() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{ print $1 }'
  else
    sha256sum "$1" | awk '{ print $1 }'
  fi
}

cache_dir=${XDG_CACHE_HOME:-$HOME/.cache}/asset_pipeline-media/$MEDIA_COMMIT/apple-hig
target=$cache_dir/$name
if [ -f "$target" ] && [ "$(sha256_of "$target")" = "$expected" ]; then
  echo "$target"
  exit 0
fi

if ! command -v gh >/dev/null 2>&1; then
  echo "fetch_image: downloading $name needs the GitHub CLI (https://cli.github.com), logged in to an account with access to $MEDIA_REPOSITORY. To see the picture without it, open the Apple page linked beside it in pages/." >&2
  exit 3
fi

no_access() {
  echo "fetch_image: could not download $name from the private repository $MEDIA_REPOSITORY. If your GitHub account has access to it, run 'gh auth login' and try again. To see the picture without access, open the Apple page linked beside it in pages/." >&2
  exit 3
}

token=$(gh auth token --hostname github.com) || no_access
mkdir -p "$cache_dir"
partial=$(mktemp "$cache_dir/.$name.XXXXXX")
trap 'rm -f "$partial"' EXIT
# The token goes to curl on standard input, which keeps it out of process lists.
printf 'Authorization: Bearer %s\n' "$token" |
  curl -fsS --proto '=https' --retry 3 -H @- -H "Accept: application/vnd.github.raw+json" -o "$partial" \
    "https://api.github.com/repos/$MEDIA_REPOSITORY/contents/$IMAGE_PATH/$name?ref=$MEDIA_COMMIT" || no_access
actual=$(sha256_of "$partial")
if [ "$actual" != "$expected" ]; then
  echo "fetch_image: sha256 mismatch for $name: expected $expected, got $actual" >&2
  exit 1
fi
mv "$partial" "$target"
trap - EXIT
echo "$target"
