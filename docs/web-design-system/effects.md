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
   (100 ms); a loop stops; a spinner keeps turning. On the web, the effect's
   CSS has a `@media (prefers-reduced-motion: reduce)` block.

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
  effect ships only if its per-frame cost stays at 4 ms or less at p95 with
  no frame over 16 ms.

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
  gates in `spec/web_latency/surfaces_thresholds.yml`).
- **Gate numbers on the pages.** Each page prints its effect's gates from one
  m4-mini-01 tap-latency lane run, on the 40-row screen and on the 120-row
  screen (the `_120` row), with the lane's status: a gate on the
  known-failures list shows its baseline and allowance. The numbers live in
  `catalog/effects/surfaces-measured.json`, beside the log excerpt they came
  from (`surfaces-lane-<commit>.md`). Refresh both from a lane log with
  `/usr/bin/ruby scripts/write_surfaces_measured.rb LANE_LOG HEAD_SHA`, whose
  header documents the JSON format, then regenerate the pages.
