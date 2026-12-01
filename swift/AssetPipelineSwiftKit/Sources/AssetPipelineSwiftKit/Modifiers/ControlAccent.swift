// ControlAccent — the "on" color of checkboxes, radio buttons, switches and
// sliders (BUILD_PLAN C1, survey row 72).
//
// The order, first match wins:
//   1. the view's own `tint_color` (it reaches Swift as the overrides'
//      `foregroundColor`);
//   2. `APSKThemeColors.controlAccent`, when it is not the system accent
//      (the app set a runtime brand tint, or the brand is a real color);
//   3. nothing: the control keeps the system accent the person chose.
//
// SwiftUI controls take it through `.tint`, which is applied once when the
// control is built; a UIKit `UISwitch` takes it as `onTintColor`. Nothing
// is recomputed per frame.

import SwiftUI

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

enum ControlAccent {
    /// The on color for a control, or nil to keep the system accent.
    static func color(explicit: APSKThemePlatformColor?) -> APSKThemePlatformColor? {
        if let explicit { return explicit }
        if APSKThemeColors.runtimeBrandTint != nil { return APSKThemeColors.controlAccent }
        #if canImport(UIKit)
        let isSystem = APSKThemeColors.controlAccent.isEqual(UIColor.tintColor)
        #else
        let isSystem = APSKThemeColors.controlAccent.isEqual(NSColor.controlAccentColor)
        #endif
        return isSystem ? nil : APSKThemeColors.controlAccent
    }

    /// The knob color a switch needs on `onColor`: nil keeps the system's
    /// white knob when it reaches the 3:1 non-text contrast of WCAG 1.4.11;
    /// a lighter tint gets the darker of white and black instead.
    static func switchKnob(on onColor: APSKThemePlatformColor, dark: Bool) -> APSKThemePlatformColor? {
        let fill = APSKThemeColors.resolved(onColor, dark: dark)
        let white = APSKThemeColors.srgb(1, 1, 1, 1)
        if APSKThemeColors.contrastRatio(white, fill) >= 3 { return nil }
        return APSKThemeColors.contrastingLabel(on: fill)
    }
}

extension View {
    /// Tints a selection control with its accent (see `ControlAccent`).
    func apskControlAccent(explicit: APSKThemePlatformColor?) -> AnyView {
        guard let accent = ControlAccent.color(explicit: explicit) else { return AnyView(self) }
        return AnyView(tint(TextEntryTheme.swiftColor(accent)))
    }
}
