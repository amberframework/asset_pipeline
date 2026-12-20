# Vector choices and custom slider knobs

Use glyphs from `UI::Icon::Glyph` in the standard Apple controls. Each name maps to a 24-point path in the shipped icon set. Use the same choices in light and dark.

```crystal
type = UI::SegmentedControl.new(%w(Repair Build Inspect))
type.segment_icons = [UI::Icon::Glyph::Wrench, UI::Icon::Glyph::Hammer, UI::Icon::Glyph::Search]
crew = UI::Stepper.new(1.0, 8.0, 2.0)
crew.label = "Crew"
crew.label_icon = :people
hours = UI::Slider.new(1.0, 8.0, 3.0)
hours.accessibility_label = "Hours"
hours.knob_icon = :crystal
```

Supply one glyph per choice. The native bridge raises `ArgumentError` on a nonempty list of the wrong length. Empty choices keep the usual labels. Set either single glyph to `nil` to restore the platform appearance. Use the automatic style for these controls. Expressive sliders and custom drawn segments have their own geometry.

The labels remain the accessible names. The glyph is decorative. A disabled control takes priority over pressing, hovering, selection and rest. The knob uses the slider's binding, limits, increment, accent and adjustable accessibility element. A reduced-motion knob changes ink without expanding. SwiftUI code can also use `APSKControlGlyph(.hammer, selected: true)`.

To verify the paths and selection states, run `crystal-alpha spec spec/web/ui/icons`. For the native cases compile all SwiftKit sources together with `spec/native_macos/control_icons.swift` using `swiftc -parse-as-library` and run the resulting executable.
