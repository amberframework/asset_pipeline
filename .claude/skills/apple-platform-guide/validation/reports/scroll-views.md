---
slug: scroll-views
verdict: PASS_WITH_NOTES
validated_at: 2026-04-17T15:09:56Z
iteration: 2
verdict_per_appearance:
  macos_light: PASS
  macos_dark:  PASS
  ios_light:   PASS_WITH_NOTES
  ios_dark:    PASS_WITH_NOTES
---

# Scroll views -- Visual validation

## HIG reference
![HIG ref](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/components-scroll-view-intro.png)

## Rendered -- macOS (light)
![macOS light](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-platform-guide/validation/screenshots/scroll-views-macos-light.png)

## Rendered -- macOS (dark)
![macOS dark](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-platform-guide/validation/screenshots/scroll-views-macos-dark.png)

## Rendered -- iOS (light)
![iOS light](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-platform-guide/validation/screenshots/scroll-views-ios-light.png)

## Rendered -- iOS (dark)
![iOS dark](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-platform-guide/validation/screenshots/scroll-views-ios-dark.png)

## Verdict: PASS_WITH_NOTES

This refresh finally makes the scroll-view studies read like intentional
examples instead of generic long lists. Both hosts now place the viewport on a
centered study plate with visible amber gutters, and the iOS capture now shows
content extending beyond the lower edge so the scrolling boundary is apparent.

### What improved
- macOS now uses a compact `Archive` card with a fixed viewport and shorter row
  copy, so the clipped boundary is the focus.
- iOS now uses a longer row set inside the same fixed viewport, which makes the
  overflow visible in the static screenshot instead of implying that everything
  fits.

### Remaining notes
1. Static captures still do not show transient scroll indicators.
2. The study uses simple numbered rows rather than richer mixed content, so it
   demonstrates the container clearly but not the whole expressive range of a
   production scroll view.

Those notes are minor enough to keep the row promoted.
