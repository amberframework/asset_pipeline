#!/usr/bin/env python3
"""Point the HIG pages at one commit of amberframework/asset_pipeline-media.

The illustrations live in the media repository, not in this shard, so that an
app installing asset_pipeline does not download them. This script:

  1. hashes every file in IMAGES_DIR (a checkout of the media repository's
     .claude/skills/apple-hig/images/, or the images/ folder convert.py just
     wrote) and writes images.sha256 next to SKILL.md;
  2. rewrites each image link in pages/*.md, whether it reads ../images/<name>
     or names an earlier media commit, to the raw URL at COMMIT;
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
MEDIA_REPOSITORY = "amberframework/asset_pipeline-media"
IMAGE_PATH = ".claude/skills/apple-hig/images"
LINK = re.compile(
    r"\]\((?:\.\./images/|https://raw\.githubusercontent\.com/"
    + re.escape(MEDIA_REPOSITORY)
    + r"/[0-9a-f]{40}/"
    + re.escape(IMAGE_PATH)
    + r"/)([^)\s]+)\)"
)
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

    base = f"https://raw.githubusercontent.com/{MEDIA_REPOSITORY}/{commit}/{IMAGE_PATH}/"
    # Rewrite every page in memory first, so a missing image changes nothing.
    missing = set()
    rewritten = {}
    for page in sorted(PAGES_DIR.glob("*.md")):
        text = page.read_text()

        def pin(match):
            name = match.group(1)
            if name not in names:
                missing.add(name)
            return f"]({base}{name})"

        pinned = LINK.sub(pin, text)
        if pinned != text:
            rewritten[page] = pinned
    if missing:
        sys.exit("pin_images: pages link to images the folder lacks: " + ", ".join(sorted(missing)))

    fetcher = FETCHER.read_text()
    updated, count = re.subn(r"^MEDIA_COMMIT=[0-9a-f]{40}$", f"MEDIA_COMMIT={commit}", fetcher, flags=re.M)
    if count != 1:
        sys.exit("pin_images: fetch_image.sh has no MEDIA_COMMIT line")

    MANIFEST.write_text("".join(lines))
    for page, pinned in rewritten.items():
        page.write_text(pinned)
    FETCHER.write_text(updated)
    print(f"pin_images: {len(lines)} images at {commit}")


if __name__ == "__main__":
    main(sys.argv)
