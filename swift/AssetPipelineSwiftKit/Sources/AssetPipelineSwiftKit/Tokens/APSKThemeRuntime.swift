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
// Nothing here runs per view or per frame: setting the tint mixes its state
// colors once, and controls read stored colors at mount.

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import SwiftUI

extension APSKThemeColors {
    /// The brand tint the app installed (`APSKRuntime.setBrandTint`), or nil
    /// for the system accent. Main thread only, like the rest of the runtime.
    /// Setting it mixes the tint's state colors once (`runtimeTintColors`)
    /// and drops the colors controls read at mount (`APSKThemeMountColors`),
    /// so the next mount builds them again, once.
    static var runtimeBrandTint: APSKThemePlatformColor? = nil {
        didSet {
            // Renderers set the tint on every render; the same tint keeps
            // the stored colors.
            if oldValue == nil, runtimeBrandTint == nil { return }
            if let oldValue, let runtimeBrandTint, oldValue.isEqual(runtimeBrandTint) { return }
            runtimeTintColors = runtimeBrandTint.map(RuntimeTintColors.init(tint:))
            APSKThemeMountColors.forget()
        }
    }

    /// A runtime brand tint's derived colors, mixed in OKLab once when the
    /// tint is set; every read after that is a stored color.
    struct RuntimeTintColors {
        let label: APSKThemePlatformColor
        let hovered: APSKThemePlatformColor
        let pressed: APSKThemePlatformColor
        let disabled: APSKThemePlatformColor
        let selection: APSKThemePlatformColor

        init(tint: APSKThemePlatformColor) {
            label = APSKThemeColors.contrastingLabel(on: tint)
            hovered = APSKThemeColors.runtimeTint(tint, effect: .hovered)
            pressed = APSKThemeColors.runtimeTint(tint, effect: .pressed)
            disabled = APSKThemeColors.runtimeTint(tint, effect: .disabled)
            selection = APSKThemeColors.brandSelection(tint)
        }

        func color(for effect: SystemAccentEffect) -> APSKThemePlatformColor {
            switch effect {
            case .hovered: return hovered
            case .pressed: return pressed
            case .disabled: return disabled
            }
        }
    }

    /// The stored state colors of the runtime brand tint, nil without one.
    private(set) static var runtimeTintColors: RuntimeTintColors? = nil

    /// The selection background for a brand tint: the tint mixed into the
    /// canvas of each appearance at the token share (`selectionFraction`, the
    /// web's `--ap-color-selection-background`). The tint is only known at
    /// run time, so this mix runs on the device, once, when the tint is set
    /// (`RuntimeTintColors`).
    static func brandSelection(_ tint: APSKThemePlatformColor) -> APSKThemePlatformColor {
        let light = mix(resolved(tint, dark: false), into: resolved(surfaceCanvas, dark: false), share: selectionFraction)
        let dark = mix(resolved(tint, dark: true), into: resolved(surfaceCanvas, dark: true), share: selectionFraction)
        return dynamic(light: light, dark: dark)
    }

    /// White or black, whichever reaches the higher WCAG contrast on `fill`.
    static func contrastingLabel(on fill: APSKThemePlatformColor) -> APSKThemePlatformColor {
        let white = srgb(1, 1, 1, 1)
        let black = srgb(0, 0, 0, 1)
        return contrastRatio(white, fill) >= contrastRatio(black, fill) ? white : black
    }

    /// `share` of `color` mixed into `base` in OKLab, the same mix as the
    /// token build (`ColorMath.mix`) and CSS `color-mix(in oklab, ...)`.
    static func mix(_ color: APSKThemePlatformColor, into base: APSKThemePlatformColor, share: CGFloat) -> APSKThemePlatformColor {
        let top = oklab(srgbComponents(color))
        let bottom = oklab(srgbComponents(base))
        let lab = (
            bottom.0 + (top.0 - bottom.0) * share,
            bottom.1 + (top.1 - bottom.1) * share,
            bottom.2 + (top.2 - bottom.2) * share
        )
        let rgb = srgbFromOklab(lab)
        return srgb(rgb.0, rgb.1, rgb.2, 1)
    }

    /// Gamma-encoded sRGB (0...1) to OKLab (Björn Ottosson's matrices).
    static func oklab(_ c: (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)) -> (CGFloat, CGFloat, CGFloat) {
        func linear(_ x: CGFloat) -> CGFloat { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let r = linear(c.red), g = linear(c.green), b = linear(c.blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }

    /// OKLab back to gamma-encoded sRGB, clamped to 0...1.
    static func srgbFromOklab(_ lab: (CGFloat, CGFloat, CGFloat)) -> (CGFloat, CGFloat, CGFloat) {
        func encode(_ x: CGFloat) -> CGFloat {
            let v = x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
            return min(max(v, 0), 1)
        }
        let l = pow(lab.0 + 0.3963377774 * lab.1 + 0.2158037573 * lab.2, 3)
        let m = pow(lab.0 - 0.1055613458 * lab.1 - 0.0638541728 * lab.2, 3)
        let s = pow(lab.0 - 0.0894841775 * lab.1 - 1.2914855480 * lab.2, 3)
        return (
            encode(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            encode(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            encode(-0.0041960863 * l - 0.7034418368 * m + 1.7076956941 * s)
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

/// The theme colors a control reads when it mounts, worked out once per
/// brand tint and then shared by every view: whether the caret and the
/// control accent differ from the system's, the SwiftUI colors `.tint`
/// takes, and the selection colors. A mount reads stored values here and
/// does no color math. `APSKThemeColors.runtimeBrandTint` drops it when the
/// tint changes; the next read builds it again. Main thread only.
struct APSKThemeMountColors {
    /// The on color of selection controls, nil to keep the system accent.
    let controlAccent: APSKThemePlatformColor?
    /// `controlAccent` as the SwiftUI color `.tint` takes.
    let controlAccentTint: Color?
    /// The UIKit switch's on track for `controlAccent`, darkened until the
    /// white knob reaches 3:1 (`ControlAccent.switchTrack`); nil on macOS
    /// and with the system accent.
    let controlAccentSwitchTrack: APSKThemePlatformColor?
    /// The caret's SwiftUI color, nil when it is the system accent (the
    /// field keeps the platform default and needs no tint).
    let caretTint: Color?
    /// The caret of an invalid field.
    let caretErrorTint: Color
    /// The caret and selection colors a focused text view takes.
    let caret: APSKThemePlatformColor
    let caretError: APSKThemePlatformColor
    let selectionBackground: APSKThemePlatformColor?
    let selectionText: APSKThemePlatformColor

    private static var stored: APSKThemeMountColors?

    /// The shared colors, built on the first read after a tint change.
    static var current: APSKThemeMountColors {
        if let stored { return stored }
        let built = APSKThemeMountColors()
        stored = built
        return built
    }

    static func forget() { stored = nil }

    private init() {
        #if canImport(UIKit)
        let systemAccent = UIColor.tintColor
        #else
        let systemAccent = NSColor.controlAccentColor
        #endif
        let hasRuntimeTint = APSKThemeColors.runtimeBrandTint != nil
        let theme = NativeTheme.current
        let accent = theme?.optional(\.primary) ?? APSKThemeColors.controlAccent
        controlAccent = hasRuntimeTint || !accent.isEqual(systemAccent) ? accent : nil
        controlAccentTint = controlAccent.map(Self.swiftColor)
        #if canImport(UIKit)
        controlAccentSwitchTrack = controlAccent.map { ControlAccent.switchTrack(on: $0) }
        #else
        controlAccentSwitchTrack = nil
        #endif
        caret = accent
        caretError = theme?.platform(\.error) ?? APSKThemeColors.caretError
        caretTint = hasRuntimeTint || !caret.isEqual(systemAccent) ? Self.swiftColor(caret) : nil
        caretErrorTint = Self.swiftColor(caretError)
        selectionBackground = theme?.optional(\.selection) ?? APSKThemeColors.selectionBackground
        selectionText = theme?.platform(\.ink) ?? APSKThemeColors.selectionText
    }

    static func swiftColor(_ color: APSKThemePlatformColor) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: color)
        #else
        return Color(nsColor: color)
        #endif
    }
}
