// AppKitShapeControls — what the layer-drawn AppKit controls of wave C6b
// share: the connected segmented control, the gliding segmented control
// (AppKitSegmentedControl.swift) and the split button
// (AppKitSplitButton.swift). Colors resolved from a view's appearance, a
// text layer at the screen's scale, the press and release timing, and the
// strings a C caller passes.

#if os(macOS)
import AppKit
import Foundation

enum APSKShapeControlMetrics {
    /// Every control here is 32 points tall, so a 16-point radius is a
    /// fully round end.
    static let height: CGFloat = 32
    static let roundRadius: CGFloat = 16
    /// The space between the label and each side of a segment or half.
    static let textPadding: CGFloat = 16
    static let font = NSFont.systemFont(ofSize: 13)

    /// The text's drawn width, rounded up to whole points.
    static func textWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The text line's height, for centering a text layer vertically.
    static var lineHeight: CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }
}

/// The press and release motion of these controls (design guide section
/// 1.3): press-in shape on `spring-interactive`, release and selection on
/// `spring-snappy`, colors at once on a press and over `duration-fast`
/// with `ease-out` afterwards.
enum APSKShapeControlMotion {
    static var press: APSKMotionSpring { AssetPipelineMotion.springInteractive }
    static var release: APSKMotionSpring { AssetPipelineMotion.springSnappy }
    static var colorDuration: CFTimeInterval { AssetPipelineMotion.durationFast }
    static var colorCurve: CAMediaTimingFunction { AssetPipelineMotion.easeOut.timingFunction }

    /// Sets a color at once (a press) or with the release fade.
    static func setColor(_ layer: CALayer, keyPath: String, to color: CGColor?, instant: Bool) {
        if instant {
            APSKLayerColorFade.set(layer, keyPath: keyPath, to: color)
        } else {
            APSKLayerColorFade.set(layer, keyPath: keyPath, to: color, duration: colorDuration, curve: colorCurve)
        }
    }
}

/// The colors of one appearance (light or dark), resolved to `CGColor`.
struct APSKShapeControlPalette {
    let label: CGColor
    let neutralFill: CGColor
    let neutralFillPressed: CGColor
    let track: CGColor
    let pressTint: CGColor
    let accent: CGColor
    let accentPressed: CGColor
    let onAccent: CGColor

    /// Resolves the dynamic system colors under *appearance*. The pressed
    /// accent is one step darker: the accent mixed with 15 % black.
    init(appearance: NSAppearance) {
        var resolved: [CGColor] = []
        appearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor
            resolved = [
                NSColor.labelColor.cgColor,
                NSColor.labelColor.withAlphaComponent(0.08).cgColor,
                NSColor.labelColor.withAlphaComponent(0.16).cgColor,
                NSColor.labelColor.withAlphaComponent(0.06).cgColor,
                NSColor.labelColor.withAlphaComponent(0.08).cgColor,
                accent.cgColor,
                (accent.usingColorSpace(.sRGB)?.blended(withFraction: 0.15, of: .black) ?? accent).cgColor,
                NSColor.white.cgColor,
            ]
        }
        label = resolved[0]
        neutralFill = resolved[1]
        neutralFillPressed = resolved[2]
        track = resolved[3]
        pressTint = resolved[4]
        accent = resolved[5]
        accentPressed = resolved[6]
        onAccent = resolved[7]
    }
}

enum APSKShapeControlLayers {
    /// A centered, single-line text layer in the controls' font.
    static func textLayer(_ text: String) -> CATextLayer {
        let layer = CATextLayer()
        layer.string = text
        layer.font = APSKShapeControlMetrics.font
        layer.fontSize = APSKShapeControlMetrics.font.pointSize
        layer.alignmentMode = .center
        layer.truncationMode = .end
        layer.isWrapped = false
        disableActions(on: layer)
        return layer
    }

    /// A shape layer whose path, fill and frame change only through the
    /// control's own animations.
    static func shapeLayer() -> CAShapeLayer {
        let layer = CAShapeLayer()
        disableActions(on: layer)
        return layer
    }

    /// Turns off every implicit animation the controls' layers could add.
    static func disableActions(on layer: CALayer) {
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        for key in ["fillColor", "foregroundColor", "backgroundColor", "opacity", "cornerRadius", "transform", "string", "contentsScale"] {
            layer.actions?[key] = NSNull()
        }
    }
}

enum APSKCStrings {
    /// The strings of a C array of *count* NUL-terminated UTF-8 strings (a
    /// NULL entry reads as an empty string).
    static func array(_ pointer: UnsafePointer<UnsafePointer<CChar>?>?, count: Int32) -> [String] {
        guard let pointer, count > 0 else { return [] }
        return (0..<Int(count)).map { index in pointer[index].map { String(cString: $0) } ?? "" }
    }

    static func string(_ pointer: UnsafePointer<CChar>?) -> String? {
        pointer.map { String(cString: $0) }
    }
}

/// One accessibility child of a layer-drawn control (a segment, a half of
/// the split button): a role, a label, an optional value, a frame in the
/// owner's coordinates, and a press.
final class APSKLayerAccessibilityElement: NSAccessibilityElement {
    var onPress: () -> Bool = { false }
    var value: () -> Any? = { nil }

    override func accessibilityPerformPress() -> Bool { onPress() }
    override func accessibilityValue() -> Any? { value() }
    override func isAccessibilityElement() -> Bool { true }
}
#endif
