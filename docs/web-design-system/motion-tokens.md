# Motion tokens and the control lifecycle runtime

Every control in asset_pipeline moves on one set of motion tokens, and every
control on the web runs its action phases through one module,
`public/js/ap-controls.js`. This page lists the tokens, shows where each
platform reads them, and explains how the web lane checks the timings.

The contract behind these numbers is the design guide (states, timing table,
gates). The token source is `UI::DesignTokens::MotionScale` in
`src/ui/design_tokens.cr`.

## The tokens

| Token | Value | Used for |
|---|---|---|
| `duration-instant` | 80 ms | focus out |
| `duration-fast` | 150 ms | hover, press out, focus in, disabled, cross-fades |
| `duration-base` | 240 ms | success, error, success back to rest |
| `duration-slow` | 420 ms | the revert window of a value control |
| `delay-busy` | 80 ms | how long an action runs before busy shows |
| `hold-busy-min` | 300 ms | once busy shows, it stays at least this long |
| `hold-success` | 1000 ms | the success look before the control rests |
| `stagger-step` | 30 ms | the delay between siblings in a staggered entrance |
| `duration-reduced-motion` | 100 ms | the cross-fade every move becomes under Reduce Motion |
| `loop-spin` | 1000 ms | one turn of a spinner (the dot ring); it keeps turning under Reduce Motion |
| `loop-shimmer` | 1200 ms | one sweep of the skeleton shimmer |
| `loop-pulse` | 1800 ms | one ring of a pulsing status dot |
| `loop-flow` | 2000 ms | one pass of the thinking bar's gradient |
| `marquee-pace` | 2500 ms | the time a marquee strip takes to move 100 points (40 points a second) |
| `ease-standard` | `cubic-bezier(0.25, 0.1, 0.25, 1)` | Core Animation `default` |
| `ease-out` | `cubic-bezier(0, 0, 0.58, 1)` | Core Animation `easeOut` |
| `ease-in` | `cubic-bezier(0.42, 0, 1, 1)` | Core Animation `easeIn` |
| `ease-emphasized` | `cubic-bezier(0.16, 1, 0.3, 1)` | larger entrances |
| `spring-smooth` | response 0.50 s, damping fraction 1.00 | success, error messages, reverts |
| `spring-snappy` | response 0.30 s, damping fraction 0.85 | a toggle knob, a step snap |
| `spring-interactive` | response 0.15 s, damping fraction 0.86 | press scale, gesture moves |

Springs are stored as response and damping fraction (mass 1, stiffness
(2π / response)²). Each generator derives its own form from those two numbers.

## Where each platform reads them

| Platform | File | Form |
|---|---|---|
| Web | `src/ui/design_tokens/dist/web_tokens.css` | `--ap-motion-*` custom properties. Each spring is two properties: its `linear()` curve and its duration, for example `--ap-motion-spring-smooth` and `--ap-motion-spring-smooth-duration: 735ms`. |
| Swift package | `swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Tokens/AssetPipelineMotion.swift` | `AssetPipelineMotion.durationFast` and so on. Each curve is an `APSKMotionCurve` with `timingFunction` (`CAMediaTimingFunction`), `unitCurve` (`UnitCurve.bezier`, macOS 14 and iOS 17) and `animation(duration:)`. Each spring is an `APSKMotionSpring` with `animation` (SwiftUI `.spring(response:dampingFraction:)`), `makeAnimation(keyPath:)` (`CASpringAnimation`), and UIKit's `springDuration` and `bounce`. |
| Swift dist | `src/ui/design_tokens/dist/AssetPipelineTokens.swift` | `AssetPipelineTokens.Motion`, the same numbers for the SwiftUI bridge. |
| Crystal | `src/ui/motion.cr` | `UI::Motion.duration_fast` returns a `Time::Span`; `UI::Motion.for(tokens)` reads a brand's tokens. |
| Linux (GTK) | not generated yet | see the mapping table below |

Regenerate every file after changing the model:

```bash
crystal-alpha run scripts/regenerate_design_tokens.cr
```

The `linear()` curves are computed in Crystal (`UI::DesignTokens::Spring`).
`scripts/spring_linear.rb` holds the same math in Ruby, and
`spec/web/ui/design_tokens/motion_spec.cr` runs it and compares every point
to three decimals.

### Changing motion in an app

An app changes motion the way it changes colors, through a
`UI::DesignTokens::Brand` override in its own Crystal (in an Amber app,
`config/initializers/design_tokens.cr`):

```crystal
class CalmBrand < UI::DesignTokens::Brand
  protected def override_motion(scale : UI::DesignTokens::MotionScale) : UI::DesignTokens::MotionScale
    scale.copy_with(
      duration_fast_ms: 180,
      spring_snappy: UI::DesignTokens::Spring.new(response_seconds: 0.35, damping_fraction: 0.9),
    )
  end
end

tokens = UI::DesignTokens::Tokens.default.with_brand(CalmBrand.new)
```

### Reduce Motion

`web_tokens.css` ends with a `@media (prefers-reduced-motion: reduce)` block.
Under it, every spring and the revert window become the 100 ms cross-fade and
staggered entrances arrive together. Deadlines, holds and the busy delay do
not change, so the runtime's timers read the same values either way. A
spinner keeps turning, because it carries meaning; a shimmer or a pulse
stops (each effect states its own form).

The utility CSS base layer (`Components::CSS::Engine::Generator`) applies the
same rule to every page. Under Reduce Motion it stops every transition and
animation, except on owners of a reduced-motion form: controls
(`data-ap-control`) and what is inside them, effect elements
(`data-ap-effect`) and drawing icons (`data-ap-icon-draw`). On those, every
transition and animation runs once, in `--ap-motion-duration-reduced-motion`
(100 ms). Motion that carries meaning keeps running: a busy control
(`data-ap-state="busy"`, its own `::before` and `::after` spinner) and any
element marked `data-ap-reduced-motion="continue"` (the element and its
pseudo-elements, not its contents), which the effect seam writes when every
effect on a view is `ReducedMotionForm::Continue`. The base layer shortens
motion; it cannot turn a move into a fade, so an owner whose change is a move
switches to opacity in its own Reduce Motion block.

### Compatibility

`--ap-motion-spring` (the hand-drawn `linear(0, 0.35 25%, 1.08 70%, 1)`) is
gone. For one release the name stays as an alias of `--ap-motion-spring-snappy`,
with `--ap-motion-spring-duration` beside it.

### Linux mapping (not built)

No GTK renderer exists, so no GTK generator is built. When one is, it maps
the tokens like this:

| Token | GTK 4 | libadwaita |
|---|---|---|
| durations, holds, delays | `transition-duration`, `animation-duration`, `transition-delay` in GTK CSS | `AdwTimedAnimation:duration` |
| `ease-*` curves | `transition-timing-function: cubic-bezier(...)` with the same four numbers | `AdwTimedAnimation:easing` is a fixed enum; use GTK CSS for exact curves |
| springs | GTK CSS has no spring; a CSS transition takes the nearest `ease-*` curve | `AdwSpringAnimation` with `AdwSpringParams` damping ratio = damping fraction, mass 1, stiffness (2π / response)² |
| Reduce Motion | `@media (prefers-reduced-motion: reduce)` (GTK 4.20 and later) | `GtkSettings:gtk-enable-animations` |

## The web runtime: `ap-controls.js`

```html
<link rel="stylesheet" href="/assets/web_tokens.css">
<script type="module" src="/assets/ap-controls.js"></script>
```

One ES module, no build step, no outside library. It also loads
`design-system.js`, so the theme, disclosure, dialog and form behaviors come
with it. `amber-design-system.js` is now `export * from "./ap-controls.js";`,
kept for one release; load it with `type="module"`.

### What it reads and writes

| Attribute | Values | Meaning |
|---|---|---|
| `data-ap-control` | `button`, `toggle`, `text-field`, `checkbox`, `select`, `slider`, `link`, `label` | the control kind |
| `data-ap-action` | a URL | the endpoint the action posts to; it answers `{ "outcome": "success" \| "failure" \| "changed", "message": "…" }` |
| `data-ap-method` | `post` (default), `put`, `patch`, `delete` | the HTTP method |
| `data-ap-budget` | `instant`, `quick` (default), `long` | the budget class; `instant` never shows busy |
| `data-ap-optimistic` | present by default on value controls; `false` turns it off | show the new value at once and revert on failure |
| `data-ap-success` | `check` (default on buttons), `none` | the success look (CSS draws it) |
| `data-ap-error-for` | an element id | where the message goes; otherwise the module adds a `role="alert"` paragraph after the control |
| `data-ap-effect` | effect names | the element's effects (see below) |
| `data-ap-debug` | on `<html>` | turns on the debug checker |

It writes `data-ap-state="pending | busy | success | error"` (no attribute
means rest), `aria-busy="true"` while busy, and `aria-invalid="true"` plus
`aria-describedby` while in error. It dispatches `ap:pending`, `ap:busy`,
`ap:progress`, `ap:success`, `ap:error`, `ap:revert` and `ap:rest`, each a
bubbling `CustomEvent` with `detail: { from, to, at, elapsed }`, and in debug
`ap:budget-exceeded`.

It never touches hover, pressed, focus or disabled. CSS draws those through
`:hover`, `:active`, `:focus-visible` and `:disabled`, in one frame.

A tap while pending or busy is dropped. The next interaction after success
or error starts from rest. A slider's action runs once, on release.

### Its timers read the tokens

At load (and again when Reduce Motion changes) the module reads
`getComputedStyle(document.documentElement)` for `--ap-motion-delay-busy`,
`--ap-motion-hold-busy-min` and `--ap-motion-hold-success`. No timing number
is written in the JavaScript. A page without `web_tokens.css` gets one
console error naming the missing tokens.

### The effect registry

Most effects are CSS only: they key off `[data-ap-effect~="shimmer"]` and
`[data-ap-state="busy"]`. An effect that needs script registers once:

```js
import { registerEffect } from "/assets/ap-controls.js";

registerEffect("tilt", {
  attach(el, { motion, reducedMotion }) { /* start */ },
  detach(el) { /* stop */ },
});
```

One `MutationObserver` for the page calls `attach` when an element naming
the effect appears (or gains the name) and `detach` when it leaves (or drops
it). A premium module (`ap-premium-effects.js`) imports `registerEffect` the
same way: two `<script type="module">` tags, no bundler.

`trackScrollProgress(el)` keeps `--ap-scroll-progress` and
`--ap-view-progress` current where the browser has no
`animation-timeline: scroll()`, with one passive scroll listener inside
`requestAnimationFrame`. That fallback is main-thread work, which is why
scroll-linked effects are gated.

### The debug checker

With `<html data-ap-debug>`, every transition is timed to its next paint and
compared with the contract: the action starts within one frame of the input,
busy shows by 120 ms, the result shows within 50 ms of the work ending, and
the action stays inside its budget class (1 s target and 3 s limit for
`quick`). It also reads `PerformanceObserver({ type: "event",
durationThreshold: 16 })` and `long-animation-frame` entries; an input whose
next paint comes more than two frames later (Event Timing rounds to 8 ms and
counts until presentation, so the next frame reads 16 to 32 ms) has missed
its frame. A breach prints one line and flashes the control's outline once,
fading over `duration-slow` on `ease-out` (held for the reduced-motion
cross-fade under Reduce Motion); `<html data-ap-debug="console">` prints the
line alone:

```
[experience] SaveDraftButton (button) rest → pending: action started 41 ms after the input (budget 16 ms). Main thread busy 40 ms in onClick.
```

`APControls.debug.records` keeps the last 512 transitions for tests.

## The web lane: `make test-latency-web`

The lane runs the catalog page `docs/web-design-system/catalog/control-lifecycle.html`
in headless Chrome over the repo's own CDP harness
(`scripts/cdp_probes/devtools.cr`). No outside test tool is used.

- `spec/web_latency/chrome_for_testing.yml` pins Chrome for Testing's
  `chrome-headless-shell` to one version. Before every run the zip is checked
  against Google's published md5 and our recorded sha256. A mismatch fails
  the lane; there is no bypass.
- `spec/web_latency/web_latency_probe.cr` serves the page and fake action
  endpoints (with set delays), drives every control with trusted CDP input,
  traces the renderer's main thread, and writes its measurements as JSON.
- `spec/web_latency/run_web_latency_lane.rb` verifies Chrome, runs the probe,
  and compares the result with `spec/web_latency/thresholds.yml`.

| Gate | Pass |
|---|---|
| hover, press and focus | in the first frame after each input, against the settled look just before it, the catalog's own change has begun (hover: the background transition; press: the transform; focus: the 2px solid ring in `--ap-color-border-focus`), every time |
| the same check on a copy of the page without those three rules | no input reads as changed (the gate can fail) |
| frames skipped after an input | 0 (a frame that begins more than 1.5 frames after the input) |
| busy first paint | at most 120 ms after the tap |
| success or error first paint | at most 50 ms after the work ends |
| busy hold | at least 300 ms |
| timers against their token | within one frame (16.7 ms) |
| the `duration-fast` transition, median of seven | within 1.05 frames of the token (transition events land on frame boundaries) |
| long animation frames, stretches of main-thread work longer than one refresh interval | 0 |
| main-thread time per refresh interval | at most 4 ms at p95 |
| INP for the catalog page | at most 200 ms |
| every lifecycle state, the effect registry, the debug checker | as specified |
| Reduce Motion | springs and the revert window become the cross-fade; deadlines hold |

Headless Chrome has no display, so its Event Timing presentation times are
not a screen's. The lane reports them; it gates on what the frame shows (the
control's computed look in the first frame's `requestAnimationFrame`
callback) and on next-paint times taken the way the module takes them
(`requestAnimationFrame`, then a message task). INP counts every interaction
of the run except the debug check's deliberately slowed tap.

A frame is dropped when a stretch of main-thread work runs longer than one
refresh interval of the display under test. A stretch is work run back to
back: tasks less than 1 ms apart count as one, since a gap that short leaves
no time to produce a frame. A longer stretch keeps the display from getting a
frame on time. The refresh interval is measured, never assumed: the median
gap between 120 `requestAnimationFrame` callbacks on the page, recorded as
`refresh_interval_ms` and printed with the gates. At 60 Hz it is 16.67 ms and
at 120 Hz 8.33 ms. The 4 ms budget is a p95 of main-thread time per refresh
interval, with the work binned into intervals of the measured length. The
lane used to count frames whose bin held more than a fixed 16 ms of work; a
bin can hold up to one full interval, so 16.1 to 16.4 ms of work in a
16.67 ms refresh failed that limit while still making its refresh. The
busiest bin (`main_thread.max_ms`) is recorded in the result, not gated.
The effect pages (`effects.<page>.main_thread.frames_over_refresh` in
`thresholds.yml`), the disclosure, overlay and toast pages
(`main_thread.frames_over_refresh` in `overlay_thresholds.yml`) and the
surfaces pages (`worst_frames_over_refresh` in `surfaces_thresholds.yml`)
use the same rule and the same measured interval, from one shared file,
`spec/web_latency/web_frame_gate.cr`; a probe that measured no interval
stops with an error instead of assuming 60 Hz.

The Swift motion file is checked by its own target, `make test-swift-motion`
(macOS and iOS Simulator slices); `make test-web` checks the generated text.

To try the page by hand:

```bash
crystal-alpha run spec/web_latency/web_latency_probe.cr -- --serve
```
