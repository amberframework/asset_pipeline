#!/usr/bin/env python3
"""Pin the HIG pictures to one commit of the private media repository.

The pictures are Apple's. They live in the private repository
amberframework/asset_pipeline-media, and the pages here send readers to Apple's
own page for them. This script:

  1. hashes every file in IMAGES_DIR (a checkout of the media repository's
     .claude/skills/apple-hig/images/, or the images/ folder convert.py just
     wrote) and writes images.sha256 next to SKILL.md;
  2. rewrites each picture in pages/*.md that convert.py wrote as
     ![description](../images/<name>) to a link to the page's source_url on
     developer.apple.com, followed by the file name fetch_image.sh takes:
     [Picture: description](https://developer.apple.com/...) `<name>`
  3. sets MEDIA_COMMIT in fetch_image.sh to COMMIT.

Usage (from the skill folder, after committing the images to the media
repository):

    python3 _build/pin_images.py <40-character media commit> <images folder>

Uses only the Python 3 standard library.
"""

import hashlib
import re
import sys
from pathlib import Path

SKILL_ROOT = Path(__file__).resolve().parent.parent
PAGES_DIR = SKILL_ROOT / "pages"
MANIFEST = SKILL_ROOT / "images.sha256"
FETCHER = SKILL_ROOT / "fetch_image.sh"
# A description may hold one level of square brackets, such as "[App Name]".
DESCRIPTION = r"((?:[^\[\]\n]|\[[^\[\]\n]*\])*)"
EMBEDDED_PICTURE = re.compile(r"!\[" + DESCRIPTION + r"\]\((?:\.\./images/|https://[^)\s]*/images/)([^)\s/]+)\)")
PICTURE_LINK = re.compile(r"\[Picture: " + DESCRIPTION + r"\]\([^)\s]+\) `([^`\n]+)`")
SOURCE_URL = re.compile(r'^source_url: "(https://developer\.apple\.com/[^"\s]+)"$', re.M)
COMMIT = re.compile(r"\A[0-9a-f]{40}\Z")
NAME = re.compile(r"\A[A-Za-z0-9_.@-]+\Z")


def main(argv):
    if len(argv) != 3 or not COMMIT.match(argv[1]):
        sys.exit("usage: pin_images.py <40-character media commit> <images folder>")
    commit, images_dir = argv[1], Path(argv[2])
    if not images_dir.is_dir():
        sys.exit(f"pin_images: no images folder at {images_dir}")

    lines = []
    for image in sorted(images_dir.iterdir(), key=lambda p: p.name.encode()):
        if not image.is_file():
            continue
        if not NAME.match(image.name):
            sys.exit(f"pin_images: unexpected image name {image.name!r}")
        digest = hashlib.sha256(image.read_bytes()).hexdigest()
        lines.append(f"{digest}  {image.name}\n")
    if not lines:
        sys.exit(f"pin_images: {images_dir} holds no images")
    names = {line.split("  ", 1)[1].rstrip("\n") for line in lines}

    # Rewrite every page in memory first, so a missing image changes nothing.
    missing = set()
    rewritten = {}
    for page in sorted(PAGES_DIR.glob("*.md")):
        text = page.read_text(encoding="utf-8")
        source = SOURCE_URL.search(text)
        if not source:
            sys.exit(f"pin_images: {page.name} has no source_url on developer.apple.com")
        linked = EMBEDDED_PICTURE.sub(
            lambda match: f"[Picture: {match.group(1)}]({source.group(1)}) `{match.group(2)}`", text
        )
        if "![" in linked:
            sys.exit(f"pin_images: {page.name} embeds a picture this script cannot rewrite")
        missing.update(name for _, name in PICTURE_LINK.findall(linked) if name not in names)
        if linked != text:
            rewritten[page] = linked
    if missing:
        sys.exit("pin_images: pages name images the folder lacks: " + ", ".join(sorted(missing)))

    fetcher = FETCHER.read_text(encoding="utf-8")
    updated, count = re.subn(r"^MEDIA_COMMIT=[0-9a-f]{40}$", f"MEDIA_COMMIT={commit}", fetcher, flags=re.M)
    if count != 1:
        sys.exit("pin_images: fetch_image.sh has no MEDIA_COMMIT line")

    MANIFEST.write_text("".join(lines), encoding="utf-8")
    for page, linked in rewritten.items():
        page.write_text(linked, encoding="utf-8")
    FETCHER.write_text(updated, encoding="utf-8")
    print(f"pin_images: {len(lines)} images at {commit}")


if __name__ == "__main__":
    main(sys.argv)
