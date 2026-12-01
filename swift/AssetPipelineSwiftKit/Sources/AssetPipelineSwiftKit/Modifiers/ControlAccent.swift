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
// control is built; a UIKit `UISwitch` takes it as `onTintColor`. The
// accent is worked out once per brand tint (`APSKThemeMountColors`) and
// every control reads the stored color.

import SwiftUI

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

enum ControlAccent {
    /// The on color for a control, or nil to keep the system accent. A
    /// stored value (`APSKThemeMountColors`): no color math per view.
    static func color(explicit: APSKThemePlatformColor?) -> APSKThemePlatformColor? {
        explicit ?? APSKThemeMountColors.current.controlAccent
    }

    /// The SwiftUI color `.tint` takes, or nil to keep the system accent.
    static func tint(explicit: APSKThemePlatformColor?) -> Color? {
        if let explicit { return APSKThemeMountColors.swiftColor(explicit) }
        return APSKThemeMountColors.current.controlAccentTint
    }

    /// The switch's on track for `onColor`: in each appearance, the color
    /// itself when the white knob reaches the 3:1 non-text contrast of
    /// WCAG 1.4.11 on it; else the color moved toward black in OKLab, in
    /// 5 % steps, until it does. The knob keeps its system white in both
    /// the on and off states.
    static func switchTrack(on onColor: APSKThemePlatformColor) -> APSKThemePlatformColor {
        APSKThemeColors.dynamic(
            light: trackReachingKnobContrast(APSKThemeColors.resolved(onColor, dark: false)),
            dark: trackReachingKnobContrast(APSKThemeColors.resolved(onColor, dark: true))
        )
    }

    static func trackReachingKnobContrast(_ fill: APSKThemePlatformColor) -> APSKThemePlatformColor {
        let white = APSKThemeColors.srgb(1, 1, 1, 1)
        let black = APSKThemeColors.srgb(0, 0, 0, 1)
        var track = fill
        var share: CGFloat = 0
        while APSKThemeColors.contrastRatio(white, track) < 3, share < 1 {
            share = min(share + 0.05, 1)
            track = APSKThemeColors.mix(black, into: fill, share: share)
        }
        return track
    }
}

extension View {
    /// Tints a selection control with its accent (see `ControlAccent`).
    func apskControlAccent(explicit: APSKThemePlatformColor?) -> AnyView {
        guard let accent = ControlAccent.tint(explicit: explicit) else { return AnyView(self) }
        return AnyView(tint(accent))
    }
}

extension AnyView {
    /// The same, for a view already erased: with the system accent it is
    /// returned as is, with no second wrapper.
    func apskControlAccent(explicit: APSKThemePlatformColor?) -> AnyView {
        guard let accent = ControlAccent.tint(explicit: explicit) else { return self }
        return AnyView(tint(accent))
    }
}
