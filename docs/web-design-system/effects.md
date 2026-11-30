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
