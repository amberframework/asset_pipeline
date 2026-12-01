// APSKThemeRuntime — the hand-written half of the theme colors (BUILD_PLAN C1).
//
// `AssetPipelineColors.swift` is generated; this file holds what the
// generated colors read at run time:
//
//   - `runtimeBrandTint`: the brand an app installs at startup through
//     `APSKRuntime.setBrandTint` (the `apsk_runtime_set_brand_tint` C entry).
//     Every role the generator writes as the system accent (`systemAccent()`,
//     `caret`, `controlAccent`, `borderFocus`, `brandPrimary*`) follows it,
//     and `selectionBackground` turns from nil into a wash of it.
//   - WCAG 2.2 relative luminance and contrast ratio, used for the label on a
//     brand-tinted fill and by `ThemeColorsTests`.
//
// Nothing here runs per frame: the tint is stored once, and each color is
// resolved when a control is mounted or its appearance changes.

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension APSKThemeColors {
    /// The brand tint the app installed (`APSKRuntime.setBrandTint`), or nil
    /// for the system accent. Main thread only, like the rest of the runtime.
    static var runtimeBrandTint: APSKThemePlatformColor? = nil

    /// The share of the brand tint in a brand selection background, so dark
    /// and light text both stay readable on it.
    static let selectionTintShare: CGFloat = 0.35

    /// The selection background for a brand tint: the tint mixed into the
    /// panel surface of each appearance.
    static func brandSelection(_ tint: APSKThemePlatformColor) -> APSKThemePlatformColor {
        let light = mix(resolved(tint, dark: false), into: resolved(surfacePanel, dark: false), share: selectionTintShare)
        let dark = mix(resolved(tint, dark: true), into: resolved(surfacePanel, dark: true), share: selectionTintShare)
        return dynamic(light: light, dark: dark)
    }

    /// White or black, whichever reaches the higher WCAG contrast on `fill`.
    static func contrastingLabel(on fill: APSKThemePlatformColor) -> APSKThemePlatformColor {
        let white = srgb(1, 1, 1, 1)
        let black = srgb(0, 0, 0, 1)
        return contrastRatio(white, fill) >= contrastRatio(black, fill) ? white : black
    }

    /// `share` of `color` over `base`, mixed channel by channel in sRGB.
    static func mix(_ color: APSKThemePlatformColor, into base: APSKThemePlatformColor, share: CGFloat) -> APSKThemePlatformColor {
        let top = srgbComponents(color)
        let bottom = srgbComponents(base)
        return srgb(
            top.red * share + bottom.red * (1 - share),
            top.green * share + bottom.green * (1 - share),
            top.blue * share + bottom.blue * (1 - share),
            1
        )
    }

    // MARK: WCAG 2.2 contrast

    /// The sRGB channels of a color already resolved for one appearance.
    static func srgbComponents(_ color: APSKThemePlatformColor) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #if canImport(UIKit)
        if !color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            var white: CGFloat = 0
            color.getWhite(&white, alpha: &alpha)
            red = white; green = white; blue = white
        }
        #else
        let converted = color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.extendedSRGB) ?? color
        converted.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #endif
        return (red, green, blue, alpha)
    }

    /// WCAG 2.2 relative luminance of an opaque sRGB color.
    static func relativeLuminance(_ color: APSKThemePlatformColor) -> CGFloat {
        let channels = srgbComponents(color)
        func linear(_ value: CGFloat) -> CGFloat {
            let clamped = min(max(value, 0), 1)
            return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(channels.red) + 0.7152 * linear(channels.green) + 0.0722 * linear(channels.blue)
    }

    /// WCAG 2.2 contrast ratio between two opaque colors (1 to 21).
    static func contrastRatio(_ first: APSKThemePlatformColor, _ second: APSKThemePlatformColor) -> CGFloat {
        let one = relativeLuminance(first)
        let two = relativeLuminance(second)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }
}

extension APSKThemeColors {
    /// `color` resolved for the light or dark appearance (`.aqua` or
    /// `.darkAqua` on macOS, the light or dark trait collection on iOS).
    public static func resolved(_ color: APSKThemePlatformColor, dark: Bool) -> APSKThemePlatformColor {
        #if canImport(UIKit)
        return color.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        #else
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua) ?? NSAppearance.currentDrawing()
        var out = color
        appearance.performAsCurrentDrawingAppearance {
            out = color.usingColorSpace(.sRGB) ?? color
        }
        return out
        #endif
    }
}
