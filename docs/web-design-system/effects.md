# The effect seam

An effect is a visual behavior applied to a view: a shimmer, a drawn check
mark, a value roll. Every effect, in this shard or in a shard that depends on
it, plugs into the same seam, so adding one needs no renderer change.

```crystal
UI::Button.new("Save").with_effect(UI::Effects::SweepingShimmer.new)
```

## The pieces

| Piece | Where | What it does |
|---|---|---|
| `UI::Effect` | `src/ui/effect.cr` | Abstract struct every effect subclasses. |
| `UI::View#with_effect`, `#has_effects?`, `#each_effect` | `src/ui/view.cr` | One effect of each type per view; a second of the same type replaces the first. A view with no effects allocates nothing. A view that renders through a fallback view copies its effects onto the fallback (`adopt_effects_from`). |
| `UI::Effect::WebHost` | `src/ui/effect/web_host.cr` | Writes `data-ap-effect="name …"` and the effect's `--ap-*` custom properties. Called last in the web renderer's `apply_common_styles`. |
| `UI::Effect::NativeRendererHook` | `src/ui/effect/native_renderer_hook.cr` | Wraps every `visit` of the AppKit and UIKit renderers: once a visit has placed its native view, the view's effects are attached to that view's layer. A visit that renders through `fallback_view` is left to the fallback's own visit. |
| `UI::Effect::NativeHost` | `src/ui/effect/native_host.cr` | Gets the `CALayer` behind the native view and calls each effect's `attach_native(layer)`. |
| `UI::Effect::UnsupportedHost` | `src/ui/effect/unsupported_host.cr` | Android: the control keeps its static look; a debug build logs the skip once. |
| `UI::Effect::StructuralCheck` | `src/ui/effect/structural_check.cr` | Lists per-frame APIs (display links, timers, `TimelineView`) in a Swift folder. |
| `Effects/` | `swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Effects/` | `APSKEffect`, `APSKEffectHost`, `APSKEffectEnvironment`, the layer builders, the spring builder and the probe effect. Foundation and QuartzCore only, so it builds for macOS and iOS. |
| `EffectsPlatform.swift` | next to `Effects/` | The layer behind an `NSView` / `UIView` (on AppKit it turns on layer backing, which changes how a plain AppKit control such as a text field draws; only views that carry an effect get it), and the Reduce Motion setting. |

## Writing an effect

1. **Crystal type.** A struct that subclasses `UI::Effect`, declares
   `runs_on :render_server` or `runs_on :main_thread` (the build fails
   without one), carries its options as typed getters, and implements:
   - `web_attributes`: its kebab-case `data-ap-effect` name and any
     `UI::Effect::CustomProperty` (`--ap-` names only; values limited to the
     characters CSS values need);
   - `attach_native(layer : Void*)`: calls the effect's own `@_cdecl` Swift
     entry point, inside `{% if flag?(:macos) || flag?(:ios) %}`;
   - `reduced_motion_form`: `CrossFade`, `Stop` or `Continue` (design guide
     1.6);
   - `linux_fallback`: the static look and the GTK technique for when a GTK
     renderer exists.
2. **Swift class.** Adopts `APSKEffect` (`attach(to:)`, `detach()`, and
   optionally `apply(state:)` and `reduceMotionDidChange(on:)`). Its
   `@_cdecl` entry point calls
   `APSKEffectHost.attach(effect, named: "<data-ap-effect name>", to: APSKEffectHost.layer(from: pointer))`.
   The layer keeps the effect alive; attaching the same name again replaces
   it, so a repeated render leaves one effect.
3. **Web.** CSS keyed off `[data-ap-effect~="name"]` and, for state,
   `[data-ap-state="busy"]`. An effect that needs script registers with the
   web runtime's `registerEffect("name", { attach, detach })`.
4. **Timing.** Every duration, curve and spring comes from the motion tokens
   (`UI::DesignTokens::MotionScale`); `APSKEffectSpring.animation` converts a
   token's response and damping fraction into a `CASpringAnimation`.
5. **Reduce Motion.** Read `APSKEffectEnvironment.isReduceMotionOn` in
   `attach(to:)`. A move becomes `APSKEffectEnvironment.reducedMotionCrossFade()`
   (100 ms); a loop stops; a spinner keeps turning. On the web, the base
   layer holds an effect element (and its `::before` and `::after`) to one
   100 ms run of each transition and animation; its descendants stop. An
   effect whose `reduced_motion_form` is `Continue` needs nothing more:
   `WebHost` writes `data-ap-reduced-motion="continue"` on the element when
   every effect on the view is `Continue`, and that element keeps turning. A
   move switches to opacity in the effect's own
   `@media (prefers-reduced-motion: reduce)` block, because the base layer can
   shorten motion but cannot turn it into a fade.

## Where it runs, and the gate

`runs_on` is a declaration the performance gate reads
(`UI::Effect.list_of_declarations`):

- `:render_server`: the effect's Swift file holds no `CADisplayLink`,
  `CVDisplayLink`, `displayLink(target:selector:)`, `Timer`,
  `DispatchSourceTimer`, `makeTimerSource` or `TimelineView`.
  `spec/web/ui/effects/structural_check_spec.cr` runs
  `UI::Effect::StructuralCheck` over `Effects/`; a shard with its own Swift
  effects runs it over its own folder.
- `:main_thread`: the Swift file starts with
  `// apsk-effect-runs-on: main_thread <Crystal type>` (for example
  `// apsk-effect-runs-on: main_thread UI::Effects::ScrollTint`). The check
  reports a marker whose type is not declared `runs_on :main_thread`. The
  effect ships only if its main-thread cost per refresh interval stays at
  4 ms or less at p95 and no stretch of its main-thread work runs longer
  than one measured refresh interval (`effect_frames_over_refresh`; see
  `spec/native_macos/latency/README.md`).

## Control states on macOS and iOS

An effect on a control follows the control: `APSKEffect.apply(state:)` is
called with the control's state each time it changes, inside the control's
own Core Animation transaction, so the effect's change commits with the
control's and adds no commit. The states and their raw values are
`UI::Effect::ControlState` in Crystal and `APSKEffectState` in Swift.

| State | Where it comes from |
|---|---|
| hover | an `NSTrackingArea` on the control's view, made when its first effect attaches (macOS only) |
| pressed | AppKit's highlight on the AppKit button, switch and checkbox, until the mouse-up (macOS only) |
| focus | the AppKit button, switch or checkbox taking or losing the keyboard focus (macOS only) |
| disabled | the app disabling a button (`UI::Button#disabled=`, the `disabled` override), or an AppKit toggle's `disabled` override |
| pending, busy, success, error | the action contract (`ActionPhase.swift`), on macOS and iOS; busy stays on screen at least `hold-busy-min` (300 ms) |
| revert | an AppKit switch sliding back after a failed action, sent once, after error (macOS only; the checkbox jumps back and sends none) |

When several hold at once, the effect is sent the first of: disabled, busy,
pending, success and error (each until the next press), pressed, focus,
hover, rest (`APSKEffectControlState`). An effect attached to a control
already busy or disabled starts in that look. A view that is not a control
(a label, a shape) gets hover; the app can send it any state with
`UI::Effect::NativeHost.send_state(native_view, :busy)`.

On iOS, and for SwiftUI-hosted controls on macOS (a button or toggle with a
style the AppKit control cannot draw), effects get the action phases; a
hosted button also sends disabled. Pressed, focus and revert come only from
the AppKit controls.

The busy floor holds the control's own look, not the app: Crystal's
`on_outcome` runs when the action returns, so a label the outcome changes
can show before the button leaves busy (up to 220 ms with a 90 ms action).
A switch keeps its value while busy shows and slides back when the error
lands.

Each effect gets a row in the tap-latency lane, registered with one line
(`spec/native_macos/latency/README.md`, "Effect rows").

## Effects from another shard

A shard such as `premium_asset_pipeline` defines its effect structs in its
own namespace, subclassing `UI::Effect`, and its Swift effects in its own
package that depends on `AssetPipelineSwiftKit`. Its Crystal `lib` declares
its own `@_cdecl` entry points. Nothing in this shard's renderers changes:
`with_effect` takes any `UI::Effect`, and the renderers call
`attach_native` on whatever the view holds.

## Testing the seam itself

`APSKProbeEffect` draws nothing and records the calls it receives. Attach it
with `UI::Effect::LibSwiftKitEffects.apsk_effect_probe_attach(layer, name)`
and read it back with `apsk_effect_count` and `apsk_effect_is_attached`
(`spec/native_macos/effect_seam_spec.cr`). The tap-latency lane can use it to
measure the seam's own cost.

## The busy indicators (BUILD_PLAN C4)

Five views and six effects. Each view draws its static look and carries its
effect; each effect also works on its own, on any view.

| View | Effect | Survey row | Web element | Native layer work |
|---|---|---|---|---|
| `UI::Skeleton` (`.text_block`) | `UI::Effects::SweepingShimmer` | 18 | `role="status"`, `aria-busy` | a `CAGradientLayer` band whose end points sweep, in a clip with the host's corners |
| `UI::StatusDot` | `UI::Effects::PulseRing` (on the dot) | 30 | `role="status"` | a copy of the dot that grows and fades in one animation group |
| `UI::ThinkingBar` | `UI::Effects::FlowingGradient` | 66 | `role="progressbar"`, `aria-busy` | a gradient of the colors twice, sliding by its end points, under a feathered mask |
| `UI::DotRingLoader` | `UI::Effects::DotRing` | 49 | `role="progressbar"` | one dot in a `CAReplicatorLayer` with `instanceDelay` and `instanceTransform` |
| `UI::Marquee` | `UI::Effects::MarqueeScroll` (on the strip) | 05 | `role="marquee"`, the second copy and each repeat of the items `aria-hidden` | one repeating `transform.translation.x`, set again only when the strip's width changes |
| any stack | `UI::Effects::StaggeredEntrance` | 49 | children delayed by `sibling-index()` or an index `ap-controls.js` writes | each child's fade-and-rise starts one `stagger-step` later |

- **Timing.** Every loop reads its motion token (`loop-spin`, `loop-shimmer`,
  `loop-pulse`, `loop-flow`, `marquee-pace`, `stagger-step`,
  `duration-base`, `ease-out`). On the web the CSS reads the token; natively
  the effect passes the token from its `motion` option (`UI::Motion.default`,
  or an app's branded `UI::Motion.for(tokens)`) to Swift.
- **Busy trigger.** `SweepingShimmer`, `FlowingGradient` and `PulseRing` take
  `trigger: :while_busy`: the loop runs only while its control shows busy,
  and once started it runs at least `hold-busy-min`, so it never flashes. On
  the web the effect writes `data-ap-loop-after="busy"` (`-before` for the
  pulse ring, which draws on `::before`) and the CSS runs only under
  `[data-ap-state="busy"]`, which `ap-controls.js` holds for
  `hold-busy-min`. Natively `APSKBusyLoop` starts on `apply(state: .busy)`
  and schedules its stop for the end of the hold (one `asyncAfter`, never a
  per-frame callback). The native control states reach effects through the
  state hooks of BUILD_PLAN F2b.
- **Reduce Motion.** The shimmer, pulse, flow and marquee stop and show their
  static look; the staggered entrance becomes one 100 ms cross-fade; the dot
  ring keeps turning, because a spinner carries meaning (design guide 1.6).
- **One element, two loops.** The shimmer and the flowing gradient draw on
  `::after` and clip the element to its box; the pulse ring draws on
  `::before` and grows past the box. On the web, two effects that need the
  same pseudo-element, or a pulse ring with a shimmer or flow, raise
  `UI::Effect::ConflictingWebEffectsError` at render: put the pulse ring on a
  parent view, and the shimmer and flow on separate views.
- **Pulse ring color and room.** The ring copies its view's fill (a status
  dot's color); a view with no fill of its own, such as a dot ring loader,
  needs `PulseRing.new(color: ...)`, or the ring is clear. The ring grows
  past the view, so the view and its ancestors must leave room for it: a
  marquee clips its strip, so a ring belongs beside it, not on it.
- **Where it runs.** Every one is `runs_on :render_server`: Core Animation
  plays the loops and the web animates only `transform` and `opacity`, so the
  main thread does no work per frame. The web lane measures each catalog page
  (`effects.*` gates in `spec/web_latency/thresholds.yml`): at most 4 ms of
  main-thread work per refresh interval at p95, and no stretch of work longer
  than one measured refresh interval (`main_thread.frames_over_refresh`;
  `main_thread.max_ms` is recorded, not gated).
- **Web files.** `public/css/ap-effects.css` draws every effect;
  `ap-controls.js` sets a marquee's duration from its width, a stagger's
  child indices, and a `DotRing` element's dots when the renderer did not
  write them.
- **Catalog.** `docs/web-design-system/catalog/effects/` (one page per
  effect, generated by `scripts/regenerate_effects_catalog.cr`), and the
  native scene `UI::ValidationScenes::EffectsScene`, captured at 2x by
  `scripts/effects_capture/capture_effects_scene.cr`.
- **Linux.** Each effect's `linux_fallback` names its static look and the
  GTK technique for when a GTK renderer exists.

## Control shape and indicator motion (BUILD_PLAN C6b)

Two effects for any button, a new view, and two new styles on existing views.
Every press uses two curves: the press-in on `spring-interactive`, which
starts in the frame of the mouse-down, and the release on `spring-snappy`
for shape and size, with colors fading back on `ease-out` over
`duration-fast`. On the web the press-in transition is declared on
`:active` and the release is the element's own transition, so the browser
picks the right curve each way.

| API | Survey row | Web element | macOS |
|---|---|---|---|
| `UI::Effects::PressSqueeze.new(scale: 0.97)` | 56 | `data-ap-effect="press-squeeze"`, `--ap-squeeze-scale` | `APSKPressSqueeze`: the control's `sublayerTransform` scales around its center |
| `UI::Effects::LitButton.new(color: nil, corner_radius: 10.0)` | 36 | `data-ap-effect="lit-button"`, `--ap-lit-color`, `--ap-lit-radius` | `APSKLitButton`: gradient fill, top highlight, bottom shade, contact shadow and glow layers; the button gives up its bezel through `APSKEffectSurfaceHost` |
| `UI::SplitButton.new(label) { ... }` with `add_item` | 16 | a pill of two `<button>`s and a `popover` menu placed by CSS anchor positioning | `APSKAppKitSplitButton`: a layer-drawn pill, the arrow half opens an `NSMenu` |
| `SegmentedControl#style = :connected` | 17 | radio inputs in labels, `data-ap-segmented-style="connected"` | `APSKAppKitSegmentedControl`: the selected segment's corners morph to a full pill (`APSKShapeMorph`) |
| `SegmentedControl#style = :gliding` | 55 | as above, plus one `data-ap-segment-indicator` pill | `APSKAppKitSegmentedControl` with `APSKGlidingIndicator`: one pill layer glides to the new segment |
| `Toggle#style = :expressive` | 47 | `input role="switch" data-ap-toggle-style="expressive"` | `APSKExpressiveSwitch`: the thumb grows on press, slides on flip, and a check mark draws in; the default style is the drawn system-look switch (`APSKDrawnSwitch`), and `:system` is AppKit's `NSSwitch` |

- **Timing.** Press-in: `spring-interactive`. Release, flip, segment
  change and glide: `spring-snappy`. The expressive switch's revert after a
  failed action: `spring-smooth`, held to `duration-slow` so the person sees
  it go back. Colors: `ease-out` over `duration-fast`.
- **First frame.** Natively the pressed look is set inside the mouse-down's
  own Core Animation transaction: colors change at once with actions off,
  and the scale or sink starts its spring in the same commit. The lit
  button's light flips with no animation. On the web, `:active` styles
  apply on the frame of the press. The web lane checks it on each page
  (part of `effects.<page>.checks`); Swift tests check the native looks.
- **Reduce Motion.** No springs and no overshoot. The squeeze becomes a dim
  to 0.85 opacity and the lit button keeps its light flip with no sink, on
  both platforms. On macOS the morph, the glide and the switch thumb jump to
  their end state and the change cross-fades over `duration-reduced-motion`
  (100 ms). On the web the motion tokens collapse to a 100 ms ease, so the
  corners, the indicator and the thumb still travel, in 100 ms.
- **Where it runs.** Both effects are `runs_on :render_server`. On macOS
  every control animates Core Animation layer properties, and the main
  thread only starts each animation. On the web no script runs per frame:
  the squeeze and the sink are `scale` and `translate` on the compositor,
  while the corner radii, the shadows and colors, the switch thumb's `left`,
  `width` and `height`, and the gliding indicator's anchored insets take
  one style, layout and paint pass per frame on the main thread. The web
  lane measures that on each catalog page (six gates per page, plus the
  page checks that the morph shows mid-flight). The tap-latency lane has a
  row for each control (`effect_56_press_squeeze`, `effect_36_lit_button`,
  `effect_16_split_button`, `effect_17_connected_buttons`,
  `effect_47_expressive_switch`, `effect_55_gliding_indicator`), and each
  row presses or selects its control on every tap. A seventh row,
  `effect_47_expressive_switch_revert`, runs `toggle_failure` with the
  expressive switch: the helper reads its thumb's place from the thumb
  layer's presentation layer (named `apsk.expressive-switch.thumb`), since
  a render of the layers shows a Core Animation slide at its end at once.
- **Accessibility.** The split button's arrow half carries
  `menu_accessibility_label` ("More options for <label>"); the drawn segmented
  controls are radio groups on the web and expose each segment as a radio
  button natively; the expressive switch keeps the switch role.
- **What the drawn controls do not have yet.** The layer-drawn segmented
  control and split button do not receive the F2b effect states, disabled
  or busy looks, or patch updates; the split button's primary half has no
  action phases. Use the default styles where those are needed.
- **Catalog.** Pages 16, 17, 36, 47, 55 and 56 in
  `docs/web-design-system/catalog/effects/` (entries in
  `scripts/effects_catalog/control_shapes.cr`), and the native scene
  `UI::ValidationScenes::ControlShapesScene`, captured at rest, pressed,
  moving and settled, light and dark, with and without Reduce Motion, by
  `scripts/effects_capture/capture_control_shapes.cr`.
- **Linux.** Each entry's `linux_fallback` names its static look and the GTK
  technique (`AdwSplitButton`, a `.linked` box with per-corner radii, and
  GTK CSS on `:active`).
<!-- C6c row 79: transformations -->
## Transformations: label to busy pill to check (catalog item 79, C6c)

`UI::Effects::ShapeTransformation` turns a button with an action into a round
busy pill while the action runs, pops it into a check on success (or gives it
the error color and mark on a failure), and opens it back to the full button
at rest. The control keeps its size in every state: the view's frame never
animates; only the layer's mask, corner radius and contents move.

```crystal
UI::Button.new("Save") { save_document }.with_effect(UI::Effects::ShapeTransformation.new)
UI::Button.new("Pay").with_effect(UI::Effects::ShapeTransformation.new(pill_diameter: 36.0, pops_on_success: false))
```

| Option | Default | Range | Meaning |
|---|---|---|---|
| `pill_diameter` | nil | 16 to 96 points | the circle's diameter; nil makes it as tall as the button (web: its 44-point minimum height) |
| `rest_corner_radius` | 8.0 | 0 to 48 points | the full button's corner radius at rest |
| `pops_on_success` | true | | the 0.92 to 1 pop when the check shows |
| `motion` | `UI::Motion.default` | | the tokens the native timing reads |
| `tokens` | `UI::DesignTokens::Tokens.default` | | the palettes the native success and error colors come from |

- **Timing.** Busy keeps the timing table's 80 ms `delay-busy` and
  300 ms `hold-busy-min` (the action phases enforce them). Rest to busy: the
  shape closes on `spring-snappy` while the label cross-fades to the spinner
  over `duration-fast` on `ease-standard`. Busy to success: the success color
  over `duration-fast` on `ease-out` and the circle pops on `spring-snappy`,
  inside the 240 ms success window, while the check draws itself in on
  `spring-smooth` (the timing table's curve for the check): a `strokeEnd`
  draw natively, a fill sweeping a stroked-check mask on the web. Busy to
  error: the error color and mark over `duration-fast`; the message under the
  button is the button's own error message. Success to rest (after
  `hold-success`): the shape opens on `spring-snappy` and the label comes back
  over `duration-base` on `ease-standard`. Error to rest (on the next press):
  the shape, label and fill come back over `duration-fast` on
  `ease-standard`, inside the table's 200 ms maximum; on the web
  `ap-controls.js` keeps the last outcome in `data-ap-outcome` so the CSS can
  pick that timing.
- **Colors.** The success and error colors are the design tokens' `success`
  and `danger` roles: Crystal passes the light and dark values natively (the
  effect's `tokens:` argument, `UI::DesignTokens::Tokens.default` by default)
  and the effect picks the one for the app's appearance; the web reads
  `--ap-color-success` and `--ap-color-danger`.
- **Pressed look.** When the AppKit button hands its surface over, the
  effect draws the press too: the fill darkens 18 % in the frame of the
  press, with no motion, and fades back over `duration-fast` on `ease-out`.
- **How the macOS lane reads it.** The tap-latency helper renders the view's
  layer tree with `renderInContext`, which draws the mask, so a busy pill
  leaves the window background around the circle. Its busy read (label ink
  under 40 % of rest) cannot see a busy look that closes the control's
  shape, so the helper also reads busy when the drawn surface (pixels that
  differ from the window background) falls under 60 % of its rest amount.
  That read is opt-in per row: only the transformation rows switch it on
  (`busy_closes_shape: true` in the effect row registry, which calls
  `probe_watch_busy_coverage`), so every other row reads busy from the
  label ink alone, exactly as before.
- **First paint.** The web lane records busy first paint (from pointer-up)
  and success or error first paint (from the action response) on page 79 and
  gates them at 120 ms and 50 ms.
- **Reduce Motion.** macOS: the full and pill looks swap through the 100 ms
  cross-fade, with no spring and no pop. Web: every change takes the 100 ms
  fade and the pop is off. The spinner keeps turning.
- **macOS and iOS.** `APSKShapeTransformation`: a mask `CAShapeLayer` on the
  button's layer whose path morphs between `APSKShapeMorph`'s full rounded
  rectangle (3 points past the surface for the focus ring) and a centered
  circle on a `CASpringAnimation`; a band in the mask keeps the error line
  under the button visible. The AppKit button hands its surface over
  (`APSKEffectSurfaceHost`), so the effect paints the accent fill under the
  title; the control's own spinner sits inside the circle; a cap layer in the
  success or error color pops on `transform.scale` and draws its check with
  `strokeEnd`. Read-backs for specs and the lane:
  `apsk_effect_shape_transformation_shape`, `_mask_width`, `_glyph` and
  `_timing` (the token values Crystal passed).
- **Web.** `data-ap-effect="shape-transformation"`, `--ap-morph-half`,
  `--ap-morph-radius` and `data-ap-morph-pop`. The C6c row 79 block of
  `public/css/ap-effects.css` closes the button's `clip-path` from
  `inset(-6px round ...)` to `inset(0 calc(50% - half) round half)` for the
  `data-ap-state` values busy, success and error that `ap-controls.js`
  writes; the label fades with `color`, the spinner, check and error mark
  are the `::after` pseudo-element, and the pop is a `transform` keyframe.
  The button's own box keeps its width.
- **Where it runs.** `runs_on :render_server`. Natively the morph, pop and
  fades are Core Animation animations; the main thread works only on the
  state change. On the web the clip-path takes one paint pass per frame on
  the main thread while it moves; the web lane measures it on the catalog
  page (`effects.79-transformations.*`). Tap-latency rows:
  `effect_79_transformations` (slow action, success) and
  `effect_79_transformations_failure` (slow action, failure).
- **Catalog.** `docs/web-design-system/catalog/effects/79-transformations.html`
  (entry in `scripts/effects_catalog/transformations.cr`).
## C6c row 11: floating label field

`UI::TextField#style = UI::TextFieldStyle::FloatingLabel` draws the field
as an inset box with a soft tonal fill, rounded top corners and a 1-point
bottom rule. The placeholder is the label: it rests inside the box at body
size, and on focus it floats up and scales to 75 % while a 2-point accent
underline grows out from the center. The label stays up while the field
holds text. `TextFieldStyle::Automatic` stays the default.

```crystal
field = UI::TextField.new("Email")
field.style = UI::TextFieldStyle::FloatingLabel
field.keyboard_type = UI::KeyboardType::EmailAddress # on macOS, the AppKit content type
field.error_message = "Enter a full email address" # nil while the text is valid
field.disabled = false
```

| State | Web | macOS |
|---|---|---|
| Rest | `<label for>` at `top: 18px`, underline `scale: 0 1` | label `CATextLayer` with an identity transform, underline `transform.scale.x` 0 |
| Focus in | `:focus-within`: label `translate: 0 -11px; scale: 0.75` in the accent color, underline `scale: 1 1`; `ease-out` over `duration-fast` | `APSKFloatingLabelField`: the text field's `becomeFirstResponder` adds `CABasicAnimation`s on the label's `transform` and the underline's `transform.scale.x`, `ease-out` over `duration-fast` |
| Filled, unfocused | `:has(> input:not(:placeholder-shown))` keeps the label up (the input's placeholder is one space) | the label stays floated while `stringValue` is not empty |
| Focus out | the resting rule's timing, `ease-standard` over `duration-instant`, for the move and the label color | `textDidEndEditing`: the same keys and the label color, `ease-standard` over `duration-instant` |
| Error | `aria-invalid="true"` on the input (from `error_message` or from ap-controls.js through `data-ap-error-for`): label and underline in `--ap-color-danger`, message under the box as `aria-describedby` | label, underline and message line in the error color on `ease-out` over `duration-fast`; the message is the text field's accessibility help and is announced once |
| Disabled | `disabled` on the input, the wrapper at `opacity: 0.5`, cross-faded on `ease-standard` over `duration-fast` | the text field disabled, the whole field at 0.5 opacity, cross-faded on `ease-standard` over `duration-fast` in a window |

- **Timing from Crystal.** The AppKit renderer passes the curves and
  durations from `UI::Motion.for(design_tokens)` into the Swift field (21
  numbers); `apsk_floating_label_field_timing` reads them back.
- **Reduce Motion.** No slide and no scale. Web: the label's two states name
  two 100 ms opacity keyframes, so each change of state fades the label in
  at its new place, and the underline fades over the cross-fade instead of
  scaling. macOS: the end state, revealed by the 100 ms cross-fade on the
  field's content layer.
- **Where it runs.** On the web the label's `translate` and `scale` and the
  underline's `scale` run on the compositor; only the colors repaint, for
  150 ms. On macOS the main thread only handles the focus change and adds
  the animations. The web lane measures `effects.11-floating-label-field.*`
  and the tap-latency row `effect_11_floating_label_field` moves the focus
  into the first row's field on odd taps and out on even ones
  (`apsk_floating_label_field_drive_focus`).
- **What the field holds.** On macOS the field declares an AppKit content
  type (`UI::TextContentType`, the same for every text input): the app's
  `text_content_type`, else what a non-secure field's
  `keyboard_type` implies (`EmailAddress`, `URL`, `PhonePad`), else plain
  text (`apsk_floating_label_field_content_kind` reads it back). A field
  that declares nothing would pay AppKit's AutoFill heuristic, which on
  macOS 26.5 and 27.2.1 builds a new suggestion window on every focus-in
  (about 10 ms each).
- **Patches.** A mounted screen shows a new `error_message` in place
  (`apsk_floating_label_field_set_error`), keeping the field and what was
  typed.
- **Not yet.** iOS and the SwiftUI facade keep the system text field; the
  floating field does not join the AppKit renderer's tab order between
  text fields.
- **Catalog.** `docs/web-design-system/catalog/effects/11-floating-label-field.html`
  (entry in `scripts/effects_catalog/floating_label_field.cr`).

## The expressive slider (C6c row 62)

`UI::Slider#style = UI::SliderStyle::Expressive` draws the Material 3
Expressive slider; `:automatic` keeps the platform slider.

```crystal
volume = UI::Slider.new(0.0, 100.0, 60.0,
  action_builder: Proc(Float64, UI::Action).new { |level| Audio::SaveVolume.new(level) })
volume.style = UI::SliderStyle::Expressive
```

- Look: a 16-point active track to 6 points before the handle (radius 8
  outside, 2 inside), a 4 × 44 handle, a 6-point gap, the inactive track
  with a 4-point stop dot near its far end.
- Press: the handle narrows to 2 points on `spring-interactive`; release
  widens it on `ease-out` over `duration-fast`.
- Drag: the handle and both tracks follow the pointer one to one.
- Release onto a step and keyboard steps: `spring-snappy`.
- The action runs once, on release. After `ActionOutcome::Failure` the
  slider springs back to the value from before the drag on `spring-smooth`,
  held to `duration-slow` (420 ms), the active track takes the error color
  and the message shows underneath.
- Reduce Motion: macOS cross-fades to each end state over 100 ms; the web
  tokens collapse each spring to a 100 ms move.
- macOS: `APSKExpressiveSlider` (CAShapeLayer tracks, a handle layer named
  `apsk.expressive-slider.handle`), mounted by the AppKit renderer. iOS and
  Android keep the system slider. Web: a `[data-ap-slider-style="expressive"]`
  wrapper placed from `--ap-slider-value`, with the range input over it at
  opacity 0; `ap-controls.js` copies the value on `input` and when the
  lifecycle writes a value back.
- Linux: a custom GtkSnapshot widget; the static form is `GtkScale`.
- Actions run on the expressive style only: a slider given an
  `action_builder` is drawn expressive, and `SliderStyle::Automatic` on it
  raises `ArgumentError`. A screen patch keeps the mounted slider and its
  running action, as it does for the toggle.
- The native tap-latency lane times the slider's revert:
  `effect_62_slider_failure` taps a failing expressive slider in place of
  the switch of `toggle_failure` (`EffectRows.add_reverting_view`) and runs
  that row's revert gates on it (`revert_visible`, `revert_settled`,
  `revert_motion_min`, `revert_missing_taps`); the helper's revert watch
  reads the handle's presentation layer (`apsk.expressive-slider.handle`).
  `effect_62_slider_failure_screen_cost` measures what a failing, reverting
  slider costs the screen (the press row's gates). The revert's window is proved in the Swift tests (`ExpressiveSliderTests`:
  the whole `spring-smooth` spring played inside 420 ms, still moving at
  300 ms, within 0.1 % at the end).

## Surfaces: material, corner shape, patterns, avatar (BUILD_PLAN C5)

Two effects, one design token, one view. Catalog pages:
`docs/web-design-system/catalog/effects/{08-61-frosted-material,14-57-squircle-corners,43-background-patterns,45-face-crop-avatar}.html`
(`crystal-alpha run scripts/regenerate_surfaces_catalog.cr`); the native
side of each card comes from the same `UI::ValidationScenes::SurfacesScene`
(`scripts/surfaces_capture/capture_surfaces_scene.cr`).

| Piece | Survey rows | Web | macOS / iOS | Linux fallback (documented, no GTK renderer yet) |
|---|---|---|---|---|
| `UI::Effects::FrostedMaterial` | 08, 61 | `backdrop-filter: blur() saturate() brightness()` on the material step's tokens, a `color-mix` fill and a 1 px edge | `NSVisualEffectView` (`withinWindow`, material from `apple_role`) / `UIVisualEffectView` + `UIBlurEffect` by thickness; `NSGlassEffectView` / `UIGlassEffect` on 26 whenever `native_material` is `:system_default` (the default); `native_material: :frosted` keeps the blur view there too | a translucent solid fill (the step's fill, alpha + 0.25) and the same edge: GTK4 draws no backdrop blur |
| `UI::CornerShape` token (`Tokens#corner_shape`, default `Squircle`) and `View#corner_shape` | 14, 57 | `corner-shape: squircle` after every `border-radius` (`var(--ap-corner-shape)`); browsers without it draw the plain radius | `CALayer.cornerCurve = .continuous` on every rounded layer (a circle or capsule keeps `.circular`); the SwiftUI facades' `RoundedRectangle(style: .continuous)`, which read one app-wide shape per process (the last renderer's brand) | a circular `border-radius`: GTK CSS has no superellipse |
| `UI::Effects::BackgroundPattern` (`grid`, `dots`, `stripes`, `checkerboard`) | 43 | tiled gradients; also as utilities `.ap-bg-grid` and so on | one pattern layer filled with a `CGPattern` color (one tile drawn once, tiled by Core Animation) | GTK CSS `repeating-linear-gradient` / `radial-gradient`, the same as the web |
| `UI::Avatar` (`crop_mode: :face_aware` or `:center`) | 45 | the photo, which fades in once it has loaded (`ap-controls.js` holds it transparent until then; without the runtime it shows as soon as it decodes), positioned by a crop found ahead of time (`spec/fixtures/images/face_crops.json`, `scripts/find_face_crops.cr`); without one, `object-fit: cover` centered | Apple Vision face detection on a `ui-work` worker, never the main thread (the Swift side refuses there), once per photo, cached; the photo fades in on the main thread | a center crop |

- **Timing.** The material (when it appears) and the avatar photo (when it has loaded) fade in over
  `duration-fast` (150 ms) on `ease-out`; under Reduce Motion each is the
  100 ms linear cross-fade (`duration-reduced-motion`). The corner shape and
  the patterns are static (Reduce Motion: nothing changes).
- **Web-only parts.** Custom blur, saturation and brightness per material
  step (`--ap-material-*-<step>`) exist only on the web: Apple's materials
  are fixed. `prefers-reduced-transparency` makes the web material a solid
  fill; Apple does the same through its own Reduce Transparency setting.
- **Where it runs.** Both effects are `runs_on :render_server`: the window
  server blurs, Core Animation tiles, and the main thread only places the
  finished photo. The web lane for these pages is
  `spec/web_latency/run_surfaces_pages_lane.rb` (`make test-latency-web-surfaces`,
  gates in `spec/web_latency/surfaces_thresholds.yml`); its frame gate is
  `worst_frames_over_refresh`, stretches of main-thread work longer than one
  measured refresh interval.
- **Gate numbers on the pages.** Each page prints its effect's gates from one
  m4-mini-01 tap-latency lane run, on the 40-row screen and on the 120-row
  screen (the `_120` row), with the lane's status: a gate on the
  known-failures list shows its baseline and allowance. The numbers live in
  `catalog/effects/surfaces-measured.json`, beside the log excerpt they came
  from (`surfaces-lane-<commit>.md`). Refresh both from a lane log with
  `/usr/bin/ruby scripts/write_surfaces_measured.rb LANE_LOG HEAD_SHA`, whose
  header documents the JSON format, then regenerate the pages.

## Theme and color utilities (BUILD_PLAN C1)

One palette, derived the same way on every platform. The math lives in
`UI::DesignTokens::ColorMath` and `UI::DesignTokens::ThemeColors`
(`src/ui/design_tokens/theme_colors.cr`); the web writes it with
`ThemeRules` into `web_tokens.css`, and Apple platforms read it from the
generated `APSKThemeColors` (`Tokens/AssetPipelineColors.swift`). Every
palette color is baked when tokens are built. Two things mix at runtime,
because their input is only known then, and neither runs per frame: the
web's `color-mix()`, which lets a brand's CSS overrides carry their tints,
and, on Apple platforms, the states of a runtime brand tint
(`APSKRuntime.setBrandTint`): its hover, pressed, disabled and selection
colors are OKLab mixes at the same token shares (`APSKThemeRuntime.swift`),
mixed once when the tint is set, and the iOS switch track, darkened until
the white knob reaches 3:1, worked out once per tint. Controls read stored
colors at mount (`APSKThemeMountColors`): no view does color math, a baked
color is a `static let` built once, and a field whose caret and selection
are the system's own gets no tint and no focus probe. Themed fields in one
window share a single focus watcher.

| Row | Build | Web | macOS and iOS | Linux (GTK 4), documented |
|---|---|---|---|---|
| 10 | `:has()` state | `.ap-field:has([aria-invalid])`, `:has(:focus-visible)`, `.ap-option-card:has(:checked)` | state bound in code by the renderer | state bound in code (`g_object_bind_property`) |
| 21, 73 | caret | `caret-color: var(--ap-color-caret)` on `:root`; the danger color under `[aria-invalid]` | `insertionPointColor` (macOS), `tintColor` (iOS) | `caret-color` |
| 40 | state tints | `--ap-color-<role>-hovered`, `-pressed`, `-disabled` as `color-mix(in oklab, ...)`; `.ap-fill-<role>` | baked `APSKThemeColors.<role>Hovered` etc.; a system-accent fill uses the system's rollover and pressed effects, and a runtime brand tint is mixed in OKLab at the token shares, away from its label | `mix()` |
| 42 | selection | `::selection` from `--ap-color-selection-background` and `-text` | `selectedTextAttributes` with a brand; the person's highlight with the system accent; iOS takes the tint (partial) | `selection { }` |
| 72 | form-control accent | `accent-color: var(--ap-color-control-accent)` on `:root` | the system accent, or the brand tint | `@accent_bg_color` |
| 74 | readable labels | `--ap-color-<role>-label` picked by WCAG at build time; `contrast-color()` for the system accent and `.ap-fill-custom` | baked `APSKThemeColors.<role>Label` | `accent_fg_color`, else the build-time pick |
| 76 | light and dark | every color token as one `light-dark()` pair; `[data-ap-theme]` sets `color-scheme` | `NSColor(name:dynamicProvider:)`, `UIColor { traits }` | `AdwStyleManager` |

Rules the derivation keeps:

- A fill's label is black or white, whichever reaches the higher WCAG
  contrast; one of the two always reaches 4.58:1. A spec checks every
  generated pair at 4.5:1 for the default tokens and two brands.
- Hover (8 %) and pressed (16 %) move the fill away from its label color,
  so the label's contrast only grows. Disabled mixes 55 % toward the canvas.
  An app changes the fractions with `Brand#override_state_tint`.
- Mixes run in OKLab, so a tint keeps its hue.
- Timing: hover eases in over `duration-fast` on `ease-out`, press is
  instant, release eases out over `duration-fast` (design guide, section 2).
  Reduce Motion leaves color changes as they are: they are already
  cross-fades.
- Nothing runs per frame. The seven tap-latency rows (`effect_10` to
  `effect_76`) are static rows that prove no regression.

Catalog pages: `catalog/effects/10-has-state-selectors.html` to
`76-light-dark.html`, written by `scripts/regenerate_theme_catalog.cr`.

## Effects built on the seam

- Value roll and stroke draw (digit roll, stepper roll, drawn check mark): [value-motion.md](value-motion.md).
