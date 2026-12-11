// PickerOverrides — per-Picker overrides above ViewOverrides.
//
// pickerStyle : "menu" | "wheel" | "segmented" | "inline" | "navigationlink"
//                — maps to the matching SwiftUI `.pickerStyle(...)` value.
//                nil = `.menu` (SwiftUI's contextual default).
// swatchAppearance : "swatch_button" | "swatch_row" | "named_popup" |
//                "bezel_lamp" — a `UI::ColorSwatchPicker`; macOS draws the
//                palette (SwatchPickerHost.swift). nil = a plain picker.
// swatchColors : one color per option, resolved for the current appearance
//                by the renderer.
// swatchSelectionRingColor : the ring around the chosen swatch.

import Foundation

@objc(APSKPickerOverrides)
public class PickerOverrides: ViewOverrides {
    @objc public var pickerStyle: String? = nil
    @objc public var swatchAppearance: String? = nil
    @objc public var swatchColors: [APSKThemePlatformColor]? = nil
    @objc public var swatchSelectionRingColor: APSKThemePlatformColor? = nil

    @objc public override init() { super.init() }
}
