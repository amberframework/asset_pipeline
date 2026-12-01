# Layout utilities

Effect library wave C2: ten small utilities that keep a layout steady and a
control predictable. None of them moves, so none has a timing or a Reduce
Motion form, and none adds work per frame on any platform.

The catalog page is `docs/web-design-system/catalog/layout-utilities.html`
(regenerate with `crystal-alpha run scripts/regenerate_effects_catalog.cr`).
It renders `UI::ValidationScenes::EffectsScene.layout_utilities`, the same
view tree the macOS capture renders.

## On a `UI::View` (every platform)

Set these in Crystal, on the view. They are typed properties, not settings.

| Row | Utility | Crystal | Web | macOS and iOS | Linux (GTK 4, documented) |
|---|---|---|---|---|---|
| 13 | Space reserved before media loads | `view.aspect_ratio(16, 9)` or `view.aspect_ratio = UI::AspectRatio::VIDEO` | `aspect-ratio: 16 / 9` | one Auto Layout constraint at priority 999: width = height x ratio, or the free side pinned to the size the ratio gives when one side is pinned | `GtkAspectFrame` |
| 46 | A decorative overlay lets taps through | `view.pass_hits_through` (`hit_testing = UI::HitTesting::PassThrough`) | `pointer-events: none` | iOS: `isUserInteractionEnabled = false`. macOS: a `UI::ZStack` skips the view when it finds the view under the pointer | `gtk_widget_set_can_target(widget, FALSE)` |
| 44 | Spaces and line breaks kept or collapsed | `label.whitespace = UI::Whitespace::Preserve` (`Collapse`, `PreserveBreaks`, `PreserveSpaces`) | the transformed text plus `white-space-collapse` | the same transform in Crystal (`UI::Label#displayed_text`) | the same transform |
| 28 | The hero image loads first | `image.load_priority = UI::LoadPriority::High` (`UI::Image`, `UI::AsyncImage`) | `fetchpriority="high" loading="eager"`; `Low` writes `fetchpriority="low" loading="lazy"` | a `UI::AsyncImage` loads its URL with `URLSession` at `URLSessionTask.highPriority` (or `lowPriority`) | libsoup message priority |
| 35 | Text cut to N lines | `label.number_of_lines = 2` (already existed) | `-webkit-line-clamp` | SwiftUI `lineLimit` / `NSTextField.maximumNumberOfLines` | `gtk_label_set_lines` with ellipsize end |
| 52 | Formal Chinese numerals | `UI::CounterStyle::SimpChineseFormal.marker(3) # => "叁、"` | `list-style-type: simp-chinese-formal` | the marker text from Crystal (`NSTextList` has no Chinese formal format) | the marker text from Crystal |
| 67 | Centered in both directions | `UI::ZStack.new(UI::Alignment::Center)` | `display: grid; place-items: center` | the ZStack lays each child out by its alignment | `halign` / `valign` center |

`UI::CounterStyle` follows CSS Counter Styles Level 3, section 7.1.3:
`Decimal`, `CjkDecimal`, `SimpChineseInformal`, `SimpChineseFormal`,
`TradChineseInformal`, `TradChineseFormal`; values outside -9999 to 9999 fall
back to `cjk-decimal`, as in browsers.

### ZStack alignment

A `UI::ZStack` now places its children the way SwiftUI's ZStack does, with
one rule on every platform:

- a child with no natural size of its own fills the stack: stacks, grids,
  scroll views, cards, maps, web views, video players, lists, tabs and
  navigation (`UI::View#fills_overlay?` is true by default), so the common
  backdrop pattern `ZStack { VStack(background) { ... }, content }` and a map
  behind floating controls look as they did before;
- a label, a button or other control, an image, or a sized shape returns
  false from `fills_overlay?`, keeps its natural size and is placed by the stack's `alignment` (center by default);
- `Alignment::Fill` stretches every child.

An explicit width or height on the stack or on a child always wins. The
stack is as large as its largest child. On the web this is one grid cell
(`grid-area: 1 / 1` on each child, `place-self: stretch` on a child that
fills); on macOS and iOS it is `APSKOverlayStackView`, whose fill constraints
sit at priority 990, below the renderer's explicit size pins (999) and above
content hugging. **Breaking:** a label, button, other control or image inside a
ZStack used to be stretched to the stack's size; it is now centered at its natural size.
Pass `Alignment::Fill` to keep the old stretch. On the web, overlays are no
longer pinned to the top-left corner, and the first child no longer sizes the
stack on its own.

## Base rules on every rendered page (web)

`UI::Web::Renderer#inject_theme_css` adds:

- `user-select: none` (with the `-webkit-` prefix) on control labels and drag
  handles: `button`, `[role="button"]`, `[role="switch"]`, `[role="tab"]`,
  `[role="menuitem"]`, `[role="option"]`, `summary`, `label`, and any element
  an app marks `data-ap-drag-handle`. Text inputs inside a label stay
  selectable. Native control labels are never selectable, so native needs
  nothing (row 07).
- `scrollbar-gutter: stable` on the page, and on every vertical
  `UI::ScrollView`, so content does not move sideways when a scrollbar
  appears. macOS and iOS overlay scrollbars take no space (row 20).

Both sit in `@layer base`, after the layer order statement
(`@layer reset, tokens, base, components, utilities;`), so a utility class or component rule overrides
them: `select-text` makes a label selectable again, and
`scrollbar-gutter-auto` on `<html>` gives a page back its gutter.

## Utility classes (`Components::CSS`)

Tailwind names, generated on demand by `Components::CSS::Engine::Generator`:

| Row | Classes |
|---|---|
| 67 | `place-items-{start,end,center,stretch,baseline}`, `place-content-{start,end,center,stretch,between,around,evenly}`, `place-self-{auto,start,end,center,stretch}`; center anything with `grid place-items-center` |
| 35 | `line-clamp-N`, `line-clamp-none` |
| 13 | `aspect-auto`, `aspect-square`, `aspect-video`, `aspect-[W/H]` |
| 20 | `scrollbar-gutter-auto`, `scrollbar-gutter-stable`, `scrollbar-gutter-both` |
| 46 | `pointer-events-none`, `pointer-events-auto` |
| 07 | `select-none`, `select-text`, `select-all`, `select-auto` (now with the `-webkit-` prefix) |
| 44 | `whitespace-{normal,nowrap,pre,pre-line,pre-wrap,break-spaces}`, `whitespace-collapse-{collapse,preserve,preserve-breaks,preserve-spaces}` |
| 52 | `list-{none,disc,decimal,cjk-decimal,simp-chinese-informal,simp-chinese-formal,trad-chinese-informal,trad-chinese-formal}` |

## Scoped component CSS (row 38)

```crystal
class UserCard < Components::StatelessComponent
  component_css <<-CSS, scope: ".user-card"
    .button { background: var(--ap-color-brand-primary); }
    CSS
end
```

The registry holds `@scope (.user-card) { .button { ... } }`, so the rules
reach only elements inside `.user-card`. Browsers without `@scope` (Firefox
before 146) skip the whole block, so scope rules the component can do
without there. Native styling is per view already, so native needs nothing.
