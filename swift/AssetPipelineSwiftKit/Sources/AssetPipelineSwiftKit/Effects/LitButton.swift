// LitButton — a filled button that looks lit from above (survey row 36).
//
// Five layers, built once at attach, in one surface layer placed under the
// control's own content:
//
//   glow       a soft shadow in the button's own color, 8 pt down, pulled in
//              6 pt at the sides (CSS `0 8px 24px -6px`)
//   contact    a tight dark shadow where the button meets the page
//   fill       a gradient from a lighter tint of the color at the top to the
//              color at the bottom, with the corner radius
//   highlight  a 1 pt line of light along the top edge, inside the fill
//   shade      a 2 pt shade along the bottom edge, inside the fill
//   inset      the pressed look: an inner shadow along the top edge, a ring
//              just outside the fill whose shadow is pre-rendered into one
//              image (`insetShadow`, cached per size, corner radius and
//              scale), so the pressed frame composites an image instead of
//              blurring a shadow
//
// When the control hands over its surface (`APSKEffectSurfaceHost`, the
// AppKit button), the effect draws the fill and the control draws only its
// title, in white. Otherwise (a SwiftUI-hosted button, iOS) the effect adds
// the outer light only, the glow and the contact shadow, around the host's
// bounds.
//
// Press: the pressed look is set with actions off, so it is fully on screen
// in the first frame; the surface sinks 1 pt on `spring-interactive` in the
// same transaction. Release: the light fades back over `duration-fast` on
// `ease-out`, and the sink springs back on `spring-snappy`. Under Reduce
// Motion there is no sink, and the release is the 100 ms cross-fade.

import Foundation
import QuartzCore

/// The lit button look on one control.
public final class APSKLitButton: APSKEffect {
    public static let effectName = "lit-button"
    static let sinkKey = "apsk.lit-button.sink"
    static let fadeKey = "apsk.lit-button.fade"
    /// How far the pressed surface sinks, in points.
    public static let sinkPoints: CGFloat = 1

    public struct Timing {
        public let pressInResponse: Double
        public let pressInDampingFraction: Double
        public let releaseResponse: Double
        public let releaseDampingFraction: Double
        public let releaseFadeSeconds: CFTimeInterval
        public let releaseFadeCurve: CAMediaTimingFunction
        public let reducedMotionSeconds: CFTimeInterval

        public init(pressInResponse: Double, pressInDampingFraction: Double, releaseResponse: Double,
                    releaseDampingFraction: Double, releaseFadeSeconds: CFTimeInterval,
                    releaseFadeCurve: CAMediaTimingFunction, reducedMotionSeconds: CFTimeInterval) {
            self.pressInResponse = pressInResponse
            self.pressInDampingFraction = pressInDampingFraction
            self.releaseResponse = releaseResponse
            self.releaseDampingFraction = releaseDampingFraction
            self.releaseFadeSeconds = releaseFadeSeconds
            self.releaseFadeCurve = releaseFadeCurve
            self.reducedMotionSeconds = reducedMotionSeconds
        }
    }

    /// The fill color; nil uses the accent color the platform reports
    /// (`APSKLitButton.accentColor`).
    public let color: CGColor?
    public let cornerRadius: CGFloat
    public let timing: Timing

    public let surface = CALayer()
    public let glow = CALayer()
    public let contact = CALayer()
    public let fill = CAGradientLayer()
    public let highlight = CALayer()
    public let shade = CALayer()
    public let inset = CAShapeLayer()
    /// The inset's inner shadow, pre-rendered (`APSKLitButton.insetShadowImage`).
    public let insetShadow = CALayer()

    public private(set) weak var hostLayer: CALayer?
    /// Whether the control handed its surface to the effect.
    public private(set) var drawsSurface = false
    /// Whether the pressed look shows now.
    public private(set) var isPressed = false

    private var observation: NSKeyValueObservation?
    private var scaleObservation: NSKeyValueObservation?
    private weak var surfaceHost: APSKEffectSurfaceHost?
    private var hostClippedBefore = false

    /// The accent color the fill uses when none is given: the platform's
    /// accent color (`EffectsPlatform.swift`). Tests may replace it.
    public static var accentColor: () -> CGColor = { APSKEffectPlatformColors.accent() }

    public init(color: CGColor?, cornerRadius: CGFloat, timing: Timing) {
        self.color = color
        self.cornerRadius = cornerRadius
        self.timing = timing
        for layer in [surface, glow, contact, fill, highlight, shade, inset, insetShadow] {
            APSKEffectLayers.disableImplicitAnimations(on: layer)
            layer.actions?["opacity"] = NSNull()
            layer.actions?["transform"] = NSNull()
            layer.actions?["shadowPath"] = NSNull()
            layer.actions?["colors"] = NSNull()
        }
    }

    public func attach(to layer: CALayer) {
        hostLayer = layer
        // The glow reaches past the control, so the control must not clip it.
        hostClippedBefore = APSKPulseRing.clipsContent(of: layer)
        APSKPulseRing.setClipsContent(false, of: layer)
        let fillColor = color ?? Self.accentColor()
        resolveColors(fillColor)

        glow.shadowColor = fillColor
        glow.shadowOpacity = 0.6
        glow.shadowRadius = 12
        contact.shadowColor = CGColor(gray: 0, alpha: 1)
        contact.shadowOpacity = 0.4
        contact.shadowRadius = 1
        surface.addSublayer(glow)
        surface.addSublayer(contact)

        if let host = APSKEffectSurface.host(of: layer) {
            surfaceHost = host
            drawsSurface = true
            fill.masksToBounds = true
            highlight.backgroundColor = CGColor(gray: 1, alpha: 0.35)
            shade.backgroundColor = CGColor(gray: 0, alpha: 0.2)
            inset.fillColor = CGColor(gray: 0, alpha: 1)
            inset.fillRule = .evenOdd
            inset.opacity = 0
            // The ring and its shadow fade as one, as the single shadowed
            // layer they replace did.
            inset.allowsGroupOpacity = true
            inset.addSublayer(insetShadow)
            fill.addSublayer(highlight)
            fill.addSublayer(shade)
            fill.addSublayer(inset)
            surface.addSublayer(fill)
            host.effectDidTakeSurface(foreground: CGColor(gray: 1, alpha: 1))
            host.onEffectSurfaceChange = { [weak self] in self?.layout() }
        }
        // Under the control's own content: the title draws over the fill.
        layer.insertSublayer(surface, at: 0)
        observation = layer.observe(\.bounds, options: [.new]) { [weak self] _, _ in self?.layout() }
        // A move to a display with another backing scale re-renders the shadow.
        scaleObservation = layer.observe(\.contentsScale, options: [.new]) { [weak self] _, _ in self?.layout() }
        layout()
        showRestLook()
        if isPressed { showPressedLook() }
    }

    public func detach() {
        observation?.invalidate()
        observation = nil
        scaleObservation?.invalidate()
        scaleObservation = nil
        surface.removeAllAnimations()
        surface.removeFromSuperlayer()
        for layer in [glow, contact, fill, highlight, shade, inset, insetShadow] {
            layer.removeAllAnimations()
            layer.removeFromSuperlayer()
        }
        if let host = surfaceHost {
            host.onEffectSurfaceChange = nil
            host.effectDidReleaseSurface()
        }
        surfaceHost = nil
        drawsSurface = false
        if let layer = hostLayer { APSKPulseRing.setClipsContent(hostClippedBefore, of: layer) }
        hostLayer = nil
    }

    public func apply(state: APSKEffectState) {
        let pressed = state == .pressed
        guard pressed != isPressed else { return }
        isPressed = pressed
        pressed ? press() : releasePress()
    }

    // MARK: - Geometry

    private func layout() {
        guard let layer = hostLayer else { return }
        let frame = surfaceHost?.effectSurfaceFrame ?? layer.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = layer.bounds
        let radius = min(cornerRadius, min(frame.width, frame.height) / 2)
        let down = APSKEffectGeometry.down(1, in: layer)
        // Glow: 8 pt down, 6 pt in at each side (CSS spread -6).
        glow.frame = surface.bounds
        glow.shadowPath = CGPath(roundedRect: frame.insetBy(dx: 6, dy: 0), cornerWidth: radius, cornerHeight: radius, transform: nil)
        glow.shadowOffset = CGSize(width: 0, height: 8 * down)
        contact.frame = surface.bounds
        contact.shadowPath = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        contact.shadowOffset = CGSize(width: 0, height: 1 * down)
        if drawsSurface {
            fill.frame = frame
            fill.cornerRadius = radius
            let local = CGRect(origin: .zero, size: frame.size)
            let yDown = APSKEffectGeometry.isYDown(in: layer)
            // The gradient runs from the top edge to the bottom edge on screen.
            fill.startPoint = CGPoint(x: 0.5, y: yDown ? 0 : 1)
            fill.endPoint = CGPoint(x: 0.5, y: yDown ? 1 : 0)
            highlight.frame = CGRect(x: 0, y: yDown ? 0 : local.height - 1, width: local.width, height: 1)
            shade.frame = CGRect(x: 0, y: yDown ? local.height - 2 : 0, width: local.width, height: 2)
            // The inner shadow: a ring just outside the surface (clipped
            // away by the fill) casts its shadow inward, 2 pt down on screen.
            // The ring stays a shape (its edge shows through the fill's
            // rounded edge); its shadow is the cached image above it.
            inset.frame = local
            inset.path = Self.insetRing(in: local, radius: radius)
            let scale = max(layer.contentsScale, 1)
            insetShadow.frame = local
            insetShadow.contentsScale = scale
            insetShadow.contents = Self.insetShadowImage(size: local.size, radius: radius, scale: scale)
        }
        CATransaction.commit()
    }

    // MARK: - Looks

    /// The fill gradient at rest, top to bottom, and pressed (the same two
    /// colors swapped). Worked out at attach, so a press only assigns them.
    private var restColors: [CGColor] = []
    private var pressedColors: [CGColor] = []

    private func resolveColors(_ base: CGColor) {
        restColors = [Self.lighter(base, by: 0.18), base]
        pressedColors = Array(restColors.reversed())
    }

    private func showRestLook() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.opacity = 1
        contact.opacity = 1
        highlight.opacity = 1
        shade.opacity = 1
        inset.opacity = 0
        fill.colors = restColors
        CATransaction.commit()
    }

    private func showPressedLook() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.opacity = 0
        contact.opacity = 0
        highlight.opacity = 0
        shade.opacity = 0
        inset.opacity = 1
        fill.colors = pressedColors
        CATransaction.commit()
    }

    private func press() {
        guard let layer = hostLayer else { return }
        // The light flips with no motion: on screen in the first frame.
        for each in [glow, contact, highlight, shade, inset, fill] { each.removeAnimation(forKey: Self.fadeKey) }
        showPressedLook()
        guard !APSKEffectEnvironment.isReduceMotionOn else { return }
        sink(to: APSKEffectGeometry.down(Self.sinkPoints, in: layer),
             response: timing.pressInResponse, dampingFraction: timing.pressInDampingFraction)
    }

    private func releasePress() {
        let reduced = APSKEffectEnvironment.isReduceMotionOn
        let duration = reduced ? timing.reducedMotionSeconds : timing.releaseFadeSeconds
        let curve = reduced ? CAMediaTimingFunction(name: .linear) : timing.releaseFadeCurve
        for (each, from) in [(glow, Float(0)), (contact, 0), (highlight, 0), (shade, 0), (inset, 1)] {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = each.presentation()?.opacity ?? from
            fade.duration = duration
            fade.timingFunction = curve
            each.add(fade, forKey: Self.fadeKey)
        }
        let colorFade = CABasicAnimation(keyPath: "colors")
        colorFade.fromValue = pressedColors
        colorFade.duration = duration
        colorFade.timingFunction = curve
        fill.add(colorFade, forKey: Self.fadeKey)
        showRestLook()
        if reduced {
            surface.removeAnimation(forKey: Self.sinkKey)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.transform = CATransform3DIdentity
            CATransaction.commit()
        } else {
            sink(to: 0, response: timing.releaseResponse, dampingFraction: timing.releaseDampingFraction)
        }
    }

    private func sink(to offset: CGFloat, response: Double, dampingFraction: Double) {
        let target = CATransform3DMakeTranslation(0, offset, 0)
        let animation = APSKEffectSpring.animation(keyPath: "transform", response: response, dampingFraction: dampingFraction)
        animation.fromValue = NSValue(caTransform3D: surface.presentation()?.transform ?? surface.transform)
        animation.toValue = NSValue(caTransform3D: target)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.transform = target
        surface.add(animation, forKey: Self.sinkKey)
        CATransaction.commit()
    }

    // MARK: - Pre-rendered inner shadow

    /// The inner shadow's look: black at 27 %, a 2 pt blur radius, 2 pt down.
    static let insetShadowOpacity: CGFloat = 0.27
    static let insetShadowRadius: CGFloat = 2
    static let insetShadowDrop: CGFloat = 2

    /// The ring whose shadow is the inner shadow: a rectangle 20 pt past the
    /// surface with the rounded surface cut out (even-odd).
    static func insetRing(in local: CGRect, radius: CGFloat) -> CGPath {
        let ring = CGMutablePath()
        ring.addRect(local.insetBy(dx: -20, dy: -20))
        ring.addPath(CGPath(roundedRect: local, cornerWidth: radius, cornerHeight: radius, transform: nil))
        return ring
    }

    struct InsetShadowKey: Hashable {
        let width: CGFloat
        let height: CGFloat
        let radius: CGFloat
        let scale: CGFloat
    }

    /// Rendered inner shadows, per size, corner radius and backing scale (the
    /// color is always black). Main thread only.
    static var insetShadowCache: [InsetShadowKey: CGImage] = [:]

    /// The inner shadow alone (not the ring that casts it) for a surface of
    /// `size` with `radius` corners, at `scale` pixels per point. The image
    /// reads top row first as seen on screen, which is how a layer shows its
    /// contents whether or not its coordinates are flipped, so one image
    /// serves both.
    ///
    /// Core Graphics takes a blur in pixels where Core Animation takes a
    /// shadow radius in points: a layer shadow of radius r draws as a Core
    /// Graphics shadow of blur 2 r x scale, offset in pixels. The pixel test
    /// (`LitButtonShadowPixelTests`) holds the two to one level per channel.
    static func insetShadowImage(size: CGSize, radius: CGFloat, scale: CGFloat) -> CGImage? {
        let key = InsetShadowKey(width: size.width, height: size.height, radius: radius, scale: scale)
        if let known = insetShadowCache[key] { return known }
        let width = Int((size.width * scale).rounded(.up))
        let height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        // Draw the ring far off the canvas and move only its shadow back:
        // the image holds the shadow, the ring layer draws the ring. The
        // context is y-up, so "down on screen" is -y.
        let away: CGFloat = 10_000
        context.setShadow(offset: CGSize(width: 0, height: (-insetShadowDrop - away) * scale),
                          blur: 2 * insetShadowRadius * scale,
                          color: CGColor(gray: 0, alpha: insetShadowOpacity))
        context.translateBy(x: 0, y: away)
        context.addPath(insetRing(in: CGRect(origin: .zero, size: size), radius: radius))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fillPath(using: .evenOdd)
        guard let image = context.makeImage() else { return nil }
        if insetShadowCache.count >= 64 { insetShadowCache.removeAll() }
        insetShadowCache[key] = image
        return image
    }

    /// `color` mixed toward white by `amount` (0 to 1), in its own color
    /// space's components when it has three or four.
    static func lighter(_ color: CGColor, by amount: CGFloat) -> CGColor {
        guard let srgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
              let components = srgb.components, components.count >= 3 else { return color }
        let mixed = components.prefix(3).map { $0 + (1 - $0) * amount }
        return CGColor(srgbRed: mixed[0], green: mixed[1], blue: mixed[2], alpha: srgb.alpha)
    }
}

/// Attaches the lit button look to the layer. Main thread only.
@_cdecl("apsk_effect_lit_button_attach")
public func apskEffectLitButtonAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ hasColor: Int32, _ red: Double, _ green: Double, _ blue: Double, _ alpha: Double,
    _ cornerRadius: Double,
    _ pressInResponse: Double, _ pressInDampingFraction: Double,
    _ releaseResponse: Double, _ releaseDampingFraction: Double,
    _ releaseFadeSeconds: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double,
    _ reducedMotionSeconds: Double
) {
    let color = hasColor != 0 ? CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) : nil
    let timing = APSKLitButton.Timing(
        pressInResponse: pressInResponse, pressInDampingFraction: pressInDampingFraction,
        releaseResponse: releaseResponse, releaseDampingFraction: releaseDampingFraction,
        releaseFadeSeconds: releaseFadeSeconds,
        releaseFadeCurve: CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2)),
        reducedMotionSeconds: reducedMotionSeconds
    )
    let effect = APSKLitButton(color: color, cornerRadius: CGFloat(cornerRadius), timing: timing)
    APSKEffectHost.attach(effect, named: APSKLitButton.effectName, to: APSKEffectHost.layer(from: layerPointer))
}

/// 1 when the lit button on the layer shows its pressed look, 0 at rest, -1
/// when none is attached. Main thread only; used by specs and the gates.
@_cdecl("apsk_effect_lit_button_is_pressed")
public func apskEffectLitButtonIsPressed(_ layerPointer: UnsafeMutableRawPointer) -> Int32 {
    let layer = APSKEffectHost.layer(from: layerPointer)
    guard let effect = APSKEffectHost.effect(named: APSKLitButton.effectName, on: layer) as? APSKLitButton else { return -1 }
    return effect.isPressed ? 1 : 0
}

/// How many numbers `apsk_effect_lit_button_timing` writes.
let apskLitButtonTimingValueCount: Int32 = 10

/// Reads back the timings the lit button on the layer was attached with, in
/// the order the attach call takes them: press-in response and damping
/// fraction, release response and damping fraction, the release fade in
/// seconds and its curve's x1, y1, x2, y2, then the Reduce Motion fade in
/// seconds. Returns the count written (10), or 0 when none is attached.
/// Main thread only; specs use it to check what Crystal passed.
@_cdecl("apsk_effect_lit_button_timing")
public func apskEffectLitButtonTiming(_ layerPointer: UnsafeMutableRawPointer,
                                      _ out: UnsafeMutablePointer<Double>) -> Int32 {
    let layer = APSKEffectHost.layer(from: layerPointer)
    guard let effect = APSKEffectHost.effect(named: APSKLitButton.effectName, on: layer) as? APSKLitButton else { return 0 }
    let timing = effect.timing
    var first: [Float] = [0, 0]
    var second: [Float] = [0, 0]
    timing.releaseFadeCurve.getControlPoint(at: 1, values: &first)
    timing.releaseFadeCurve.getControlPoint(at: 2, values: &second)
    let values = [timing.pressInResponse, timing.pressInDampingFraction,
                  timing.releaseResponse, timing.releaseDampingFraction,
                  timing.releaseFadeSeconds,
                  Double(first[0]), Double(first[1]), Double(second[0]), Double(second[1]),
                  timing.reducedMotionSeconds]
    for (index, value) in values.enumerated() { out[index] = value }
    return apskLitButtonTimingValueCount
}
