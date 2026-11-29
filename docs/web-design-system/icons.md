# The icon set

asset_pipeline ships its own icon set: 60 icons on one 24-unit grid, one
1.75 stroke, rounded caps and joins. Object and state icons carry one filled
accent dot; action glyphs stay pure line. It replaces every emoji icon in the
catalog and demo pages.

The catalog page, `output/icons.html`, shows every icon at 16, 24 and 32 pt,
then filled at 24 pt, on a light panel and a dark panel. Serve the repository
over HTTP to open it (`/usr/bin/ruby -run -e httpd . -p 8000`, then
`http://localhost:8000/output/icons.html`): browsers load an external sprite
through `<use>` only over HTTP.

| File | What it is |
|---|---|
| `public/icons/ap-icons.svg` | The sprite, one `<symbol id="ap-icon-NAME">` per icon. The source of truth. |
| `public/icons/ap-icons.css` | The host stylesheet: size, accent default, filled variant, draw-in. |
| `swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Icons/APSKIcons.swift` | Generated: every icon as Core Graphics paths, for macOS and iOS. |
| `swift/.../Icons/APSKIconLayer.swift` | Draws one icon with shape layers. |
| `src/ui/icons/glyphs.cr` | Generated: the `UI::Icon::Glyph` enum. |
| `src/ui/icons/generator.cr` | The build-time generator for the three generated files. |
| `output/icons.html` | Generated: the catalog page. |

## The 60 icons

Actions (pure line): add, remove, close, check, chevron-down, chevron-right,
arrow-right, arrow-down, success, error, upload, folder, folder-open, user,
play, stop, reset, refresh, desktop, phone, globe, watch, layers, film, hand,
edit, copy, trash, block, note, link, share.

Objects and states (one accent dot): press, warning, info, question, search,
settings, sliders, menu, inbox, file, calendar, hourglass, handset, devices,
components, sparkle, broadcast, compass, palette, eye, tag, bell, morph,
accordion, gauge, cursor, pin, sparkle-filled.

Share, cursor, pin and sparkle-filled are new in this set; the other 56 are
the symbols on the catalog vision page.

## Web

Copy `lib/asset_pipeline/public/icons/ap-icons.svg` and `ap-icons.css` into
the app's `public/assets/`, link the stylesheet, and point `<use>` at the
sprite:

```html
<link rel="stylesheet" href="/assets/ap-icons.css">
<svg class="ap-icon" aria-hidden="true"><use href="/assets/ap-icons.svg#ap-icon-add"/></svg>
```

The icon takes the text color (`currentColor`). Give an icon that carries
meaning on its own an accessible name on its button (`aria-label`), and keep
`aria-hidden="true"` on the `<svg>`.

From Crystal, `UI::Icon` names an icon and builds the `href`:

```crystal
icon = UI::Icon.named(:chevron_down)
icon.sprite_href # => "/assets/ap-icons.svg#ap-icon-chevron-down"
UI::Icon.named(:bell, filled: true).filled? # => true
UI::Icon.named(:chevron_dwn)                 # compile error: no such Glyph member
```

`UI::IconButton` and `UI::Image` take a `UI::Icon` in wave C3, after the
phase 3 button work lands.

### Custom properties

Each `<use>` instance reads these from the `<svg>` it sits in:

| Property | Default | Effect |
|---|---|---|
| `--ap-icon-size` | `1.5rem` | Width and height (set by `ap-icons.css`). |
| `--ap-icon-accent` | `--ap-color-brand-accent` | The accent dot. |
| `--ap-icon-stroke-width` | `1.75` | Stroke on the 24-unit grid. |
| `--ap-icon-fill` | `0` | `1` fills the body (the filled variant). |
| `--ap-icon-inner` | `currentColor` | Detail color on a filled body. |
| `--ap-icon-on-fill` | `--ap-color-surface-panel` | What `data-ap-icon-filled` sets `--ap-icon-inner` to. |
| `--ap-icon-dash`, `--ap-icon-dash-offset` | none, `0` | Stroke draw-in (`data-ap-icon-draw`). |

### Filled variant

Every icon with a closed outline has a filled form, for the outline-to-filled
selected state (survey row 65). Add `data-ap-icon-filled`:

```html
<button aria-pressed="true"><svg class="ap-icon" data-ap-icon-filled aria-hidden="true"><use href="/assets/ap-icons.svg#ap-icon-bell"/></svg></button>
```

The body fills with the icon color and the details on it switch to the
surface color. Line-only icons (arrows, chevrons, add, close) look the same
filled. Sparkle-filled is the one icon whose fill is always on.

### Motion

- **Fill:** the fill fades in over `--ap-motion-duration-base` (240 ms) on
  `--ap-motion-ease-standard`, the success-motion window in the timing table.
- **Draw-in:** with `data-ap-icon-draw`, the strokes start undrawn; adding
  `data-ap-icon-drawn` draws them over the same token. Every stroke carries
  `pathLength="1"`.
- **Reduce Motion:** the strokes draw at once and the icon cross-fades in over
  100 ms; the fill and color changes take 100 ms. Deadlines do not change.
- All of it runs on the compositor; no script runs per frame.

## macOS and iOS

`APSKIcons.glyph(.bell)` returns the icon as Core Graphics paths on the
24-unit grid, one path per drawing role. `APSKIconLayer` draws it:

```swift
let icon = APSKIconLayer(iconName: .bell)
icon.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
icon.tintColor = NSColor.labelColor.cgColor
icon.accentColor = NSColor.controlAccentColor.cgColor
icon.onFillColor = NSColor.windowBackgroundColor.cgColor
icon.isFilled = true      // inside an animated CATransaction, the fill fades
icon.drawProgress = 0     // then animate to 1 to draw the strokes in
```

The layer flips its geometry, so the same paths draw upright in AppKit and
UIKit. It imports only QuartzCore and never animates on its own: the effect
that changes `isFilled` or `drawProgress` sets the duration and curve from
the motion tokens, and the animation runs on the render server. The icon
code holds no display link or timer (a spec checks this).

No SVG is parsed at runtime. The generator reads the sprite at build time;
arcs become cubic curves there.

## Linux

A Linux desktop browser uses the web sprite as any browser does. asset_pipeline
has no GTK renderer; when one exists, it can draw the same paths with Cairo
(the generator's segment list maps one to one onto `cairo_move_to`,
`cairo_line_to` and `cairo_curve_to`).

## Drawing roles

Every element in the sprite names how it is drawn, and the Swift file keeps
the same roles, so web and native paint each part alike:

| Class | Drawn as |
|---|---|
| `ap-i-line` | stroke only |
| `ap-i-body` | stroke; fills in for the filled variant |
| `ap-i-inner` | stroke on a body; takes the inner color when filled |
| `ap-i-ring` | accent fill plus stroke |
| `ap-i-dot` | accent fill, no stroke |
| `ap-i-inner-dot` | fill in the inner color, no stroke |
| `ap-i-solid` | stroke plus a fill that is always on |

## Adding or changing an icon

1. Edit `public/icons/ap-icons.svg`: draw on the 24-unit grid, give every
   element its role class, and `pathLength="1"` on every stroked element.
2. Run `crystal run scripts/regenerate_icons.cr`.
3. Run `crystal spec spec/web/ui/icons/`. It checks that the sprite, the
   Swift file and the Crystal enum name the same icons, and that the
   generated files match the sprite.
4. Run the outline check, which renders every icon on the web and through
   `APSKIconLayer` and fails when the two outlines differ by more than 1 pt:

   ```bash
   /usr/bin/ruby scripts/icon_outline_check.rb \
     --chrome PATH_TO_CHROME_FOR_TESTING --chrome-sha256 ITS_SHA256
   ```

## Light / dark appearance notes

The icons carry no color of their own: they take the text color, so they
follow the theme. The accent dot takes the brand accent token, which has its
own light and dark values. The filled variant's inner details take the panel
surface color, so they read as cut-outs on both themes.

## Customization / brand override

Change the accent by setting `--ap-icon-accent` on any ancestor, the stroke
with `--ap-icon-stroke-width`, and the size with `--ap-icon-size`. On Apple
platforms, set `tintColor`, `accentColor`, `onFillColor` and
`gridStrokeWidth` on `APSKIconLayer`.
