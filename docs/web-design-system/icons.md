# The icon set

asset_pipeline ships its own icon set: 60 icons on one 24-unit grid, one
1.75 stroke, rounded caps and joins. Object and state icons carry one filled
accent dot; action glyphs stay pure line. It replaces every emoji icon in the
catalog and demo pages.

The catalog page, `output/icons.html`, shows every icon at 16, 24 and 32 pt,
then filled at 24 pt, on a light panel and a dark panel. A capture of it:

![Every icon at 16, 24 and 32 pt and filled, on light and dark](images/icons-catalog.png)

The page itself needs the repository served
over HTTP (`/usr/bin/ruby -run -e httpd . -p 8000`, then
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
| `--ap-icon-accent` | `--ap-color-brand-accent` | The accent dot. Set it on the icon or any ancestor. |
| `--ap-icon-stroke-width` | `1.75` | Stroke on the 24-unit grid. |
| `--ap-icon-fill` | `0` | `1` fills the body (the filled variant). |
| `--ap-icon-inner` | `currentColor` | Detail color on a filled body. |
| `--ap-icon-on-fill` | `--ap-color-surface-panel` | What `data-ap-icon-filled` sets `--ap-icon-inner` to. |
| `--ap-icon-dash`, `--ap-icon-dash-offset` | none, `0` | Stroke draw-in (set by `data-ap-icon-draw`). |
| `--ap-icon-draw-duration`, `--ap-icon-draw-curve` | `--ap-motion-spring-smooth-duration`, `--ap-motion-spring-smooth` | Draw-in timing; falls back to `--ap-motion-duration-base` and `--ap-motion-ease-standard` until the spring tokens exist. |

### Filled variant

Every icon with a closed outline has a filled form, for the outline-to-filled
selected state (survey row 65). Add `data-ap-icon-filled`:

```html
<button aria-pressed="true"><svg class="ap-icon" data-ap-icon-filled aria-hidden="true"><use href="/assets/ap-icons.svg#ap-icon-bell"/></svg></button>
```

The body fills with the icon color and the details on it switch to the
surface color. 41 icons have a filled form. The other 19 are drawn from open lines: add,
remove, close, check, chevron-down, chevron-right, arrow-right, arrow-down,
press, menu, upload, hourglass, reset, refresh, hand, broadcast, gauge, link
and share. Like SF Symbols, they have no filled form and look the same with
`data-ap-icon-filled`. Sparkle-filled is the one icon
whose fill is always on.

### Motion

- **Fill:** the fill fades in over `--ap-motion-duration-base` (240 ms) on
  `--ap-motion-ease-standard`, the success-motion window in the timing table.
- **Draw-in:** with `data-ap-icon-draw`, the strokes start hidden; adding
  `data-ap-icon-drawn` draws them on `spring-smooth`, as the timing table
  draws the success check mark. Every stroked element is one subpath with
  `pathLength="1"`, so each stroke takes the whole duration, on the web and
  natively. Removing `data-ap-icon-drawn` hides the strokes at once, so a draw
  never plays backward.
- **Reduce Motion:** the strokes appear whole and the icon cross-fades in over
  100 ms; the fill and color changes take 100 ms. Deadlines do not change.
- No script runs per frame. The browser repaints the small SVG on each frame
  of a fill or draw-in (SVG fill and dash changes are paint work, not
  compositor-only), so effects built on them still run the per-frame gate.

## macOS and iOS

`APSKIcons.glyph(.bell)` returns the icon as its elements, in the sprite's
paint order, each with its drawing role and one Core Graphics path on the
24-unit grid. Every stroked element starts where the SVG element starts (a
circle at its rightmost point, a rounded rectangle at the left end of its
top edge), so a draw-in follows the same course as on the web.
`APSKIconLayer` draws the icon with one shape layer per element:

```swift
let icon = APSKIconLayer(iconName: .bell)
icon.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
icon.tintColor = NSColor.labelColor.cgColor
icon.accentColor = NSColor.controlAccentColor.cgColor
icon.onFillColor = NSColor.windowBackgroundColor.cgColor   // the surface behind the icon
let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
icon.setFilled(true, duration: AssetPipelineMotion.durationBase,
               timing: AssetPipelineMotion.easeStandard.timingFunction, reduceMotion: reduceMotion)
icon.drawIn(spring: AssetPipelineMotion.springSmooth, reduceMotion: reduceMotion)
```

- **No motion of its own.** Setting a property, laying out or resizing
  changes the layer at once: every implicit Core Animation action is off.
  Motion comes only from `setFilled(_:duration:timing:reduceMotion:)` and
  the draw-ins, with the duration, curve or spring from the motion tokens.
  `drawIn(spring:reduceMotion:)` plays a spring token as a
  `CASpringAnimation` (design guide section 4.3), which matches the web's
  735 ms `spring-smooth` draw-in; `drawIn(timing:reduceMotion:)` takes any
  `APSKStrokeDrawTiming`, and `drawIn(duration:timing:reduceMotion:)` a
  Bézier curve. All of them run on the render server.
- **Reduce Motion.** Pass the system setting (`accessibilityDisplayShouldReduceMotion`
  on macOS, `UIAccessibility.isReduceMotionEnabled` on iOS). The fill becomes
  a 100 ms linear cross-fade, and the draw-in becomes a 100 ms fade with the
  strokes whole.
- **On-fill color.** `onFillColor` is drawn for the details on a filled body.
  Set it to the surface behind the icon in each appearance (it defaults to
  white), so the details read as cut-outs in light and in dark.
- **Upright everywhere.** The grid is y-down. UIKit layers are y-down, so
  the paths draw as they are. On macOS the layer flips its paths unless it
  sits in flipped geometry (a flipped `NSView`, whose backing layer is
  geometry-flipped), so the icon is upright in both kinds of view.
- The icon code imports only QuartzCore and holds no display link or timer
  (a spec checks this).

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
   element its role class, make every stroked element one subpath, and give
   it `pathLength="1"`. The generator rejects anything else, including an
   attribute it would not draw (such as `transform`).
2. Run `crystal run scripts/regenerate_icons.cr`.
3. Run `crystal spec spec/web/ui/icons/`. It checks that the sprite, the
   Swift file and the Crystal enum name the same icons, and that the
   generated files match the sprite.
4. Run the outline check. It renders every icon on the web and through
   `APSKIconLayer`, in a y-up and a flipped host, and fails when their edges
   differ by more than 1 pt. It also proves it would catch a renderer that
   drops the filled cut-outs:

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
