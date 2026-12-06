# Value roll and stroke draw

Three effects that show a value changing (BUILD_PLAN wave C3): a number that
rolls to its new digits, a stepper that rolls its value, and a check mark that
draws itself. Each one is timed by the motion tokens
([motion-tokens.md](motion-tokens.md)), runs on the render server (Core
Animation on macOS, SwiftUI on iOS, Web Animations and CSS transitions on the
web), and turns into a 100 ms cross-fade under Reduce Motion.

Where each one runs today:

| Effect | Web | macOS | iOS |
|--------|-----|-------|-----|
| Digit roll on a label | yes | yes | not yet (the label shows the new text) |
| Stepper roll | yes | yes (AppKit stepper) | yes (SwiftUI numeric text) |
| Drawn check mark | `UI::Checkbox` and checkbox-style `UI::Toggle` | checkbox-style `UI::Toggle`; `UI::Checkbox` stays the SwiftUI checkbox | not yet (the system control) |

The AppKit stepper and the drawn check mark take their springs from the
motion tokens; a brand motion override reaches the label roll today and these
two in a follow-up.

Catalog pages, generated from the Crystal below by
`crystal-alpha run scripts/regenerate_value_motion_catalog.cr`:

| Page | Survey rows |
|------|-------------|
| `docs/web-design-system/catalog/effects/stepper-roll.html` | catalog item (stepper roll) |
| `docs/web-design-system/catalog/effects/51-drawn-check-mark.html` | 51 |
| `docs/web-design-system/catalog/effects/09-32-rolling-price.html` | 09, 32 |

## Loading it on the web

The effects live in `public/js/ap-controls.js` and
`public/css/ap-controls.css`. Load both:

```html
<link rel="stylesheet" href="/assets/ap-controls.css">
<script type="module" src="/assets/ap-controls.js"></script>
```

## The digit roll (rows 09 and 32)

`UI::Effects::DigitRoll` rolls a label's characters to its new text. The
characters are matched from the right (so `$129` to `$99` keeps the last
`9`, rolls `2` to `9` and `1` to `$`, and closes the first slot). Each
changed character leaves and its replacement arrives on `spring-snappy`
(the arriving glyph tips in from 70° and leans 0.28 em in from the side the
change came from); the glyph fades on the same spring as its move.

```crystal
price = UI::Label.new("$45").with_effect(UI::Effects::DigitRoll.new)
# Later, on a patch:
price.text = "$36" # the digits roll down: the new number is lower

# A count that always rolls up, whichever way it changes:
counter.with_effect(UI::Effects::DigitRoll.new(direction: :up))
```

| Direction | What rolls which way |
|-----------|----------------------|
| `FollowChange` (default) | a higher number arrives from below, a lower one from above |
| `Up` | always arrives from below |
| `Down` | always arrives from above |

The web renderer writes `data-ap-effect="digit-roll"` and
`--ap-roll-direction`; `ap-controls.js` keeps the real text in a visually
hidden span for screen readers and rolls an `aria-hidden` copy. You can also
roll any element yourself with `APControls.rollText(el, text, {upward})`.

On macOS the effect draws the glyphs from the label's own font (tabular
digits) in an `APSKDigitRollLayer` over the `NSTextField` and hides the
field's own text while it is attached. Because the roll needs that text
field, a label with a digit roll keeps its list row an `NSStackView`: in a
list that mounts only its visible rows, the row is not laid out as a row
line whose labels draw their own text. When the list reuses a row view for
a row scrolling into view, the rolled label (and a stepper's value, below)
shows the new row's text at once, with no roll from the old row's; a patch
of a row on screen rolls as usual. Linux shows the new text at once.

## The stepper roll

`UI::Stepper` rolls its value with the same effect. `roll_direction` picks
the direction (`FollowChange` by default: plus rolls up, minus rolls down, a
wrap from the maximum to the minimum rolls as plus). The value is written
with the decimal places its `step_value` needs (`9`, or `2.5` for a step of
0.5), the same on every platform.

```crystal
guests = UI::Stepper.new(0.0, 99.0, 2.0) { |value| booking.guests = value.to_i } # minimum, maximum, value
guests.label = "Guests"
guests.roll_direction = UI::Effects::DigitRoll::Direction::FollowChange
```

macOS renders an `NSStepper` beside a rolling value field; a patch that only
changes the value keeps the stepper and rolls the field. iOS uses SwiftUI's
`.contentTransition(.numericText(countsDown:))` on `spring-snappy`. The web
stepper is a `role="group"` with minus and plus buttons (each at least the
touch target) around an `<output aria-live="polite">`; a step fires an
`ap:change` event with the new value.

## The drawn check mark (row 51)

A checkbox (`UI::Checkbox`, or `UI::Toggle` with `ToggleStyle::Checkbox`)
draws its mark like a pen: in on `spring-smooth` within the `duration-base`
success window (240 ms), and out on `ease-out` over the `duration-slow`
revert window (420 ms) when its action fails. The undraw starts at once and
is still moving at 300 ms (90 % of the way at 311 ms), so the person sees
the value go back. Under Reduce Motion the mark cross-fades over 100 ms.

On the web the mark is an SVG path with `pathLength="1"` and a
`stroke-dashoffset` transition on the `spring-smooth` `linear()` curve. On
macOS the `ToggleStyle::Checkbox` toggle is an `NSButton` checkbox whose box
and mark are drawn layers (`APSKDrawnCheckbox`), so the click, focus ring and
accessibility stay AppKit's; `UI::Checkbox` stays the SwiftUI checkbox.

## Stroke draw in Swift

`APSKStrokeDraw.draw(_:to:timing:reduceMotion:)` moves any `CAShapeLayer`s'
`strokeEnd`. `APSKStrokeDrawTiming` is `.spring(spring)` (the spring until it
settles), `.springCurve(spring, within:)` (the spring's curve fitted into a
window, sampled at the same 21 points as the web's `linear()` token) or
`.curve(curve, duration:)`. `APSKIconLayer.drawIn(spring:reduceMotion:)` and
`drawIn(timing:reduceMotion:)` use it for icons.

## Measured

The web latency lane (`make test-latency-web`) opens each page, rolls and
draws, and gates main-thread time (4 ms at p95), long frames (none), each
motion's length against its token (within one frame), the direction of each
roll and the Reduce Motion form. Native captures in light, dark and Reduce
Motion come from `scripts/effects_capture/capture_value_motion_scene.cr`.
