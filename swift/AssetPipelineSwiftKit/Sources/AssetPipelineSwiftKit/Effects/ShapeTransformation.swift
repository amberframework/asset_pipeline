// ShapeTransformation — one button turns into a round busy pill, pops into a
// check on success (or takes the error color and glyph on failure), and
// opens back to the full button at rest: the catalog's Transformations item
// (lane and catalog number 79, BUILD_PLAN 1.2).
//
// The control keeps its size in every state: the view's frame never moves.
// A mask `CAShapeLayer` on the control's layer morphs between the full
// rounded rectangle and a circle as tall as the button, centered on it
// (`APSKShapeMorph`, so the morph is a path spring on the render server).
// Three layers of the effect's own sit inside the mask:
//
//   fill   the button's surface: when the control hands it over
//          (`APSKEffectSurfaceHost`, the AppKit button) the effect paints
//          the accent fill under the title, so the circle is a solid disc;
//          a control that cannot hand it over keeps its own bezel, clipped
//   cap    a disc the size of the circle, above the control's content, in
//          the success or error color, with the check mark or the error
//          glyph drawn on it; hidden at rest and while busy
//   band   a second mask part that keeps whatever the control draws above
//          or below its surface (the error line under the button) visible
//
// The control's own busy spinner sits at the surface's center, inside the
// circle; the control's own check mark is covered by the cap.
//
// Timing (all from the motion tokens, passed from Crystal):
//   rest -> busy      the shape closes on `spring-snappy`; the label
//                     cross-fades to the spinner over `duration-fast` on
//                     `ease-standard` (the timing table's busy row)
//   busy -> success   the cap fades in over `duration-fast` (`ease-out`)
//                     and pops from 0.92 to 1 on `spring-snappy`; the check
//                     draws itself in on `spring-smooth` (the timing table)
//   busy -> error     the cap fades in over `duration-fast` (`ease-out`)
//                     with the error glyph; no pop
//   -> rest           the shape opens on `spring-snappy`; the cap fades out
//                     and the label cross-fades back on `ease-standard`, over
//                     `duration-base` after success and `duration-fast` after
//                     an error (the table's 200 ms maximum)
// The success and error colors are the design tokens' `success` and
// `danger`, light and dark, picked by the appearance the app shows.
// Under Reduce Motion every shape change is the 100 ms cross-fade between
// the full and the pill look, with no spring and no pop (design guide 1.6).
//
// Main-thread work happens only on the state change itself.

import Foundation
import QuartzCore

/// The label-to-pill-to-check transformation on one control.
public final class APSKShapeTransformation: APSKEffect {
    public static let effectName = "shape-transformation"
    static let morphKey = "apsk.shape-transformation.morph"
    static let popKey = "apsk.shape-transformation.pop"
    static let drawKey = "apsk.shape-transformation.draw"
    static let capFadeKey = "apsk.shape-transformation.cap"
    /// Core Animation keeps a transition under `kCATransition` whatever key
    /// it is added under, so the label fade uses that key.
    static let labelFadeKey = kCATransition
    static let pressFadeKey = "apsk.shape-transformation.press"
    /// How much darker the fill is while the button is held (mixed toward
    /// black), the same step an AppKit push button's bezel takes.
    public static let pressedDarkening: CGFloat = 0.18
    /// The scale the success cap pops from.
    public static let popFromScale: CGFloat = 0.92
    /// How far the full shape reaches past the surface, so a focus ring
    /// around the control stays visible at rest.
    public static let focusRingOutset: CGFloat = 3

    /// The two shapes the mask takes. The raw values are what the read-back
    /// entry point returns.
    public enum Shape: Int32 {
        case full = 0
        case pill = 1
    }

    /// The glyph the cap shows. The raw values are what the read-back entry
    /// point returns.
    public enum Glyph: Int32 {
        case none = 0
        case check = 1
        case error = 2
    }

    public struct Timing: Equatable {
        /// The shape's spring (`spring-snappy`): response in seconds and
        /// damping fraction.
        public let morphResponse: Double
        public let morphDampingFraction: Double
        /// The label-to-spinner cross-fade and the cap's color fade-in
        /// (`duration-fast`).
        public let fadeSeconds: CFTimeInterval
        /// The fade back to rest (`duration-base`).
        public let restFadeSeconds: CFTimeInterval
        /// The fades' curves: `ease-standard` for the label, `ease-out` for
        /// the cap's color.
        public let standardCurve: [Float]
        public let outCurve: [Float]
        /// The Reduce Motion cross-fade (`duration-reduced-motion`).
        public let reducedMotionSeconds: CFTimeInterval
        /// The check mark's draw-in spring (`spring-smooth`).
        public let drawResponse: Double
        public let drawDampingFraction: Double

        public init(morphResponse: Double, morphDampingFraction: Double, fadeSeconds: CFTimeInterval,
                    restFadeSeconds: CFTimeInterval, standardCurve: [Float], outCurve: [Float],
                    reducedMotionSeconds: CFTimeInterval, drawResponse: Double, drawDampingFraction: Double) {
            self.drawResponse = drawResponse
            self.drawDampingFraction = drawDampingFraction
            self.morphResponse = morphResponse
            self.morphDampingFraction = morphDampingFraction
            self.fadeSeconds = fadeSeconds
            self.restFadeSeconds = restFadeSeconds
            self.standardCurve = standardCurve
            self.outCurve = outCurve
            self.reducedMotionSeconds = reducedMotionSeconds
        }

        func curve(_ points: [Float]) -> CAMediaTimingFunction {
            guard points.count == 4 else { return CAMediaTimingFunction(name: .default) }
            return CAMediaTimingFunction(controlPoints: points[0], points[1], points[2], points[3])
        }
    }

    /// The success and error colors in the light and dark appearance, from
    /// the design tokens Crystal passes (`success` and `danger`).
    public struct ResultColors {
        public let successLight: CGColor
        public let successDark: CGColor
        public let errorLight: CGColor
        public let errorDark: CGColor

        public init(successLight: CGColor, successDark: CGColor, errorLight: CGColor, errorDark: CGColor) {
            self.successLight = successLight
            self.successDark = successDark
            self.errorLight = errorLight
            self.errorDark = errorDark
        }

        /// The color of *glyph* in the appearance the app shows now.
        public func color(for glyph: Glyph, dark: Bool) -> CGColor? {
            switch glyph {
            case .check: return dark ? successDark : successLight
            case .error: return dark ? errorDark : errorLight
            case .none: return nil
            }
        }
    }

    /// The pill's diameter in points; nil makes it as tall as the surface.
    public let pillDiameter: CGFloat?
    /// The corner radius of the full shape at rest, in points.
    public let restCornerRadius: CGFloat
    /// Whether the success cap pops from 0.92 to 1.
    public let popsOnSuccess: Bool
    public let timing: Timing
    public let colors: ResultColors

    public let mask = CAShapeLayer()
    public let band = CAShapeLayer()
    public let fill = CALayer()
    public let cap = CAShapeLayer()
    public let glyphLayer = CAShapeLayer()

    /// The fill color when the effect draws the surface. Tests may replace it.
    public static var accentColor: () -> CGColor = { APSKEffectPlatformColors.accent() }
    /// Whether the app shows the dark appearance now. Tests may replace it.
    public static var isDarkAppearance: () -> Bool = { APSKEffectPlatformColors.isDarkAppearance() }

    public private(set) weak var hostLayer: CALayer?
    /// The shape the mask's model path shows now.
    public private(set) var shape: Shape = .full
    /// The glyph the cap shows now.
    public private(set) var glyph: Glyph = .none
    /// Whether the control handed its surface to the effect.
    public private(set) var drawsSurface = false
    /// Whether the fill shows its pressed (darker) look now.
    public private(set) var isPressed = false
    private var restFill: CGColor?
    private var pressedFill: CGColor?

    private weak var surfaceHost: APSKEffectSurfaceHost?
    private var observation: NSKeyValueObservation?
    private var maskBefore: CALayer?
    private var laidOutSurface: CGRect = .null
    private var laidOutBounds: CGRect = .null

    public init(pillDiameter: CGFloat?, restCornerRadius: CGFloat, popsOnSuccess: Bool, timing: Timing, colors: ResultColors) {
        self.colors = colors
        self.pillDiameter = pillDiameter
        self.restCornerRadius = restCornerRadius
        self.popsOnSuccess = popsOnSuccess
        self.timing = timing
        for layer in [mask, band, fill, cap, glyphLayer] as [CALayer] {
            APSKEffectLayers.disableImplicitAnimations(on: layer)
            layer.actions?["opacity"] = NSNull()
            layer.actions?["transform"] = NSNull()
            layer.actions?["path"] = NSNull()
            layer.actions?["fillColor"] = NSNull()
            layer.actions?["strokeEnd"] = NSNull()
        }
        mask.fillColor = CGColor(gray: 0, alpha: 1)
        band.fillColor = CGColor(gray: 0, alpha: 1)
        mask.addSublayer(band)
        cap.opacity = 0
        glyphLayer.fillColor = nil
        glyphLayer.strokeColor = CGColor(gray: 1, alpha: 1)
        glyphLayer.lineCap = .round
        glyphLayer.lineJoin = .round
        cap.addSublayer(glyphLayer)
    }

    // MARK: - Geometry

    /// The control's surface in the host layer's coordinates.
    public var surfaceFrame: CGRect {
        guard let layer = hostLayer else { return .zero }
        let frame = surfaceHost?.effectSurfaceFrame ?? layer.bounds
        return frame.isEmpty ? layer.bounds : frame
    }

    /// The circle the pill closes to, centered on *surface*.
    public static func pillRect(in surface: CGRect, diameter: CGFloat?) -> CGRect {
        let side = min(diameter ?? surface.height, surface.width, max(surface.height, diameter ?? 0))
        return CGRect(x: surface.midX - side / 2, y: surface.midY - side / 2, width: side, height: side)
    }

    /// The mask path for *shape* around *surface*. Both paths come from
    /// `APSKShapeMorph.path`, so they share one element sequence and morph
    /// point by point.
    public func path(for shape: Shape, surface: CGRect) -> CGPath {
        switch shape {
        case .full:
            let outset = Self.focusRingOutset
            return APSKShapeMorph.path(in: surface.insetBy(dx: -outset, dy: -outset),
                                       radii: .uniform(restCornerRadius + outset))
        case .pill:
            let circle = Self.pillRect(in: surface, diameter: pillDiameter)
            return APSKShapeMorph.path(in: circle, radii: .uniform(circle.width / 2))
        }
    }

    /// The width of the mask's model path: the full surface (plus the focus
    /// ring outset) at rest, the circle's diameter as a pill.
    public var maskModelWidth: CGFloat { mask.path?.boundingBoxOfPath.width ?? 0 }

    // MARK: - APSKEffect

    public func attach(to layer: CALayer) {
        hostLayer = layer
        if let host = APSKEffectSurface.host(of: layer) {
            surfaceHost = host
            drawsSurface = true
            let accent = Self.accentColor()
            restFill = accent
            pressedFill = Self.darker(accent, by: Self.pressedDarkening)
            fill.backgroundColor = accent
            host.effectDidTakeSurface(foreground: CGColor(gray: 1, alpha: 1))
            host.onEffectSurfaceChange = { [weak self] in self?.layout() }
            layer.insertSublayer(fill, at: 0)
        }
        layer.addSublayer(cap)
        maskBefore = layer.mask
        layer.mask = mask
        observation = layer.observe(\.bounds, options: [.new]) { [weak self] _, _ in self?.layout() }
        layout()
    }

    public func detach() {
        observation?.invalidate()
        observation = nil
        for each in [mask, band, fill, cap, glyphLayer] as [CALayer] { each.removeAllAnimations() }
        if let layer = hostLayer {
            if layer.mask === mask { layer.mask = maskBefore }
        }
        fill.removeFromSuperlayer()
        cap.removeFromSuperlayer()
        if let host = surfaceHost {
            host.onEffectSurfaceChange = nil
            host.effectDidReleaseSurface()
        }
        surfaceHost = nil
        drawsSurface = false
        isPressed = false
        restFill = nil
        pressedFill = nil
        maskBefore = nil
        hostLayer = nil
        shape = .full
        glyph = .none
        laidOutSurface = .null
        laidOutBounds = .null
    }

    public func apply(state: APSKEffectState) {
        showPressed(state == .pressed)
        switch state {
        case .busy:
            close(label: true)
            showCap(.none)
        case .success:
            close(label: false)
            showCap(.check)
        case .error:
            close(label: false)
            showCap(.error)
        case .pending, .revert:
            // Pending is the 80 ms before busy shows: the shape waits for it.
            break
        case .rest, .hover, .pressed, .focus, .disabled:
            open()
        }
    }

// MARK: - Pressed look

/// The fill darkens in the frame of the press, with no motion (the
/// timing table's press-in color row), and fades back over
/// `duration-fast` on `ease-out` when the press ends. A control that
/// keeps its own bezel shows the bezel's own pressed look instead.
private func showPressed(_ pressed: Bool) {
    guard pressed != isPressed, drawsSurface, let restFill, let pressedFill else { return }
    isPressed = pressed
    let from = fill.presentation()?.backgroundColor ?? fill.backgroundColor
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fill.backgroundColor = pressed ? pressedFill : restFill
    CATransaction.commit()
    guard !pressed else {
        fill.removeAnimation(forKey: Self.pressFadeKey)
        return
    }
    let fade = CABasicAnimation(keyPath: "backgroundColor")
    fade.fromValue = from
    fade.toValue = restFill
    if reducesMotion {
        fade.duration = timing.reducedMotionSeconds
    } else {
        fade.duration = timing.fadeSeconds
        fade.timingFunction = timing.curve(timing.outCurve)
    }
    fill.add(fade, forKey: Self.pressFadeKey)
}

/// *color* mixed toward black by *amount* (0 to 1), in sRGB.
static func darker(_ color: CGColor, by amount: CGFloat) -> CGColor {
    guard let srgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
          let components = srgb.components, components.count >= 3 else { return color }
    let mixed = components.prefix(3).map { $0 * (1 - amount) }
    return CGColor(srgbRed: mixed[0], green: mixed[1], blue: mixed[2], alpha: srgb.alpha)
}

// MARK: - Moves

    private var reducesMotion: Bool { APSKEffectEnvironment.isReduceMotionOn }

    private func close(label: Bool) {
        guard shape != .pill else { return }
        shape = .pill
        morph()
        if label { fadeContent(seconds: timing.fadeSeconds) }
    }

    /// Back to rest. Error to rest takes `duration-fast` on `ease-standard`
    /// (the timing table's 200 ms maximum); success to rest takes
    /// `duration-base`.
    private func open() {
        let fromError = glyph == .error
        let seconds = fromError ? timing.fadeSeconds : timing.restFadeSeconds
        showCap(.none, fadeSeconds: seconds)
        guard shape != .full else { return }
        shape = .full
        morph(easingOver: fromError ? timing.fadeSeconds : nil)
        fadeContent(seconds: seconds)
    }

    /// Moves the mask to the current shape: on `spring-snappy`, or, with
    /// *easingOver*, on `ease-standard` over that many seconds (the way
    /// back from an error, which the timing table holds to 200 ms).
    private func morph(easingOver seconds: CFTimeInterval? = nil) {
        let target = path(for: shape, surface: surfaceFrame)
        guard !reducesMotion else {
            // The Reduce Motion form: the new shape at once, through the
            // cross-fade Crystal passed (`duration-reduced-motion`).
            mask.removeAnimation(forKey: Self.morphKey)
            APSKShapeMorph.setPathWithoutAnimation(mask, to: target)
            let fade = CATransition()
            fade.type = .fade
            fade.duration = timing.reducedMotionSeconds
            mask.add(fade, forKey: kCATransition)
            return
        }
        if let seconds {
            let from = mask.presentation()?.path ?? mask.path
            APSKShapeMorph.setPathWithoutAnimation(mask, to: target)
            let ease = CABasicAnimation(keyPath: "path")
            ease.fromValue = from
            ease.toValue = target
            ease.duration = seconds
            ease.timingFunction = timing.curve(timing.standardCurve)
            mask.add(ease, forKey: Self.morphKey)
            return
        }
        APSKShapeMorph.morph(mask, to: target, response: timing.morphResponse,
                             dampingFraction: timing.morphDampingFraction, key: Self.morphKey, reducesMotion: false)
    }

    /// Cross-fades the control's own content (its title, spinner and check
    /// mark change in this same transaction) over *seconds* on
    /// `ease-standard`; the 100 ms fade under Reduce Motion.
    private func fadeContent(seconds: CFTimeInterval) {
        guard let layer = hostLayer else { return }
        let reduced = reducesMotion
        for content in layer.sublayers ?? [] where content !== fill && content !== cap {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = reduced ? timing.reducedMotionSeconds : seconds
            fade.timingFunction = reduced ? CAMediaTimingFunction(name: .linear) : timing.curve(timing.standardCurve)
            content.add(fade, forKey: Self.labelFadeKey)
        }
    }

    private func showCap(_ next: Glyph, fadeSeconds restSeconds: CFTimeInterval? = nil) {
        guard next != glyph else { return }
        let previous = glyph
        glyph = next
        let reduced = reducesMotion
        let from = cap.presentation()?.opacity ?? cap.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch next {
        case .none:
            cap.opacity = 0
        case .check, .error:
            cap.fillColor = colors.color(for: next, dark: Self.isDarkAppearance())
            glyphLayer.path = glyphPath(next)
            glyphLayer.lineWidth = max(cap.bounds.width * 0.11, 1.5)
            cap.opacity = 1
        }
        CATransaction.commit()

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = cap.opacity
        if reduced {
            fade.duration = timing.reducedMotionSeconds
        } else if next == .none {
            fade.duration = restSeconds ?? timing.restFadeSeconds
            fade.timingFunction = timing.curve(timing.standardCurve)
        } else {
            fade.duration = timing.fadeSeconds
            fade.timingFunction = timing.curve(timing.outCurve)
        }
        cap.add(fade, forKey: Self.capFadeKey)

        guard next == .check, !reduced else {
            cap.removeAnimation(forKey: Self.popKey)
            glyphLayer.removeAnimation(forKey: Self.drawKey)
            return
        }
        // The check draws itself in on spring-smooth (the timing table's
        // success row); the disc pops on spring-snappy.
        let draw = APSKEffectSpring.animation(keyPath: "strokeEnd", response: timing.drawResponse,
                                              dampingFraction: timing.drawDampingFraction)
        draw.fromValue = 0
        draw.toValue = 1
        glyphLayer.add(draw, forKey: Self.drawKey)
        if popsOnSuccess && previous != .check {
            let pop = APSKEffectSpring.animation(keyPath: "transform.scale", response: timing.morphResponse,
                                                 dampingFraction: timing.morphDampingFraction)
            pop.fromValue = Self.popFromScale
            pop.toValue = 1
            cap.add(pop, forKey: Self.popKey)
        }
    }

    // MARK: - Layout

    private func layout() {
        guard let layer = hostLayer else { return }
        let surface = surfaceFrame
        let bounds = layer.bounds
        guard surface != laidOutSurface || bounds != laidOutBounds else { return }
        let surfaceMoved = surface != laidOutSurface
        laidOutSurface = surface
        laidOutBounds = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = bounds
        // The parts of the control above and below its surface (the error
        // line) stay visible whatever shape the surface takes.
        let bandPath = CGMutablePath()
        if surface.minY > bounds.minY {
            bandPath.addRect(CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: surface.minY - bounds.minY))
        }
        if bounds.maxY > surface.maxY {
            bandPath.addRect(CGRect(x: bounds.minX, y: surface.maxY, width: bounds.width, height: bounds.maxY - surface.maxY))
        }
        band.frame = mask.bounds
        band.path = bandPath
        if surfaceMoved {
            // A moved surface takes its shape at once; a morph in flight
            // ends where the new geometry is.
            mask.removeAnimation(forKey: Self.morphKey)
            mask.path = path(for: shape, surface: surface)
            fill.frame = surface
            fill.cornerRadius = min(restCornerRadius, surface.height / 2)
            let circle = Self.pillRect(in: surface, diameter: pillDiameter)
            cap.frame = circle
            cap.path = CGPath(ellipseIn: CGRect(origin: .zero, size: circle.size), transform: nil)
            glyphLayer.frame = cap.bounds
            switch glyph {
            case .check, .error: glyphLayer.path = glyphPath(glyph)
            case .none: break
            }
            glyphLayer.lineWidth = max(circle.width * 0.11, 1.5)
        }
        CATransaction.commit()
    }

    /// The path of *glyph* in the cap, the right way up on screen whether or
    /// not the host layer's coordinates are flipped.
    func glyphPath(_ glyph: Glyph) -> CGPath? {
        let bounds = cap.bounds
        guard let drawn = glyph == .check ? Self.checkPath(in: bounds) : (glyph == .error ? Self.errorGlyphPath(in: bounds) : nil) else {
            return nil
        }
        guard let layer = hostLayer, !APSKEffectGeometry.isYDown(in: layer) else { return drawn }
        var flip = CGAffineTransform(translationX: 0, y: bounds.maxY + bounds.minY).scaledBy(x: 1, y: -1)
        return drawn.copy(using: &flip)
    }

    /// A check mark inside a disc of *bounds*, drawn as one stroke so
    /// `strokeEnd` draws it in. The points are y-down (top of the screen at
    /// minY); `glyphPath` flips them for a y-up layer.
    static func checkPath(in bounds: CGRect) -> CGPath {
        let w = bounds.width, h = bounds.height
        let path = CGMutablePath()
        path.move(to: CGPoint(x: bounds.minX + w * 0.29, y: bounds.minY + h * 0.52))
        path.addLine(to: CGPoint(x: bounds.minX + w * 0.44, y: bounds.minY + h * 0.67))
        path.addLine(to: CGPoint(x: bounds.minX + w * 0.72, y: bounds.minY + h * 0.36))
        return path
    }

    /// An exclamation mark inside a disc of *bounds*: a bar and a dot.
    static func errorGlyphPath(in bounds: CGRect) -> CGPath {
        let w = bounds.width, h = bounds.height
        let path = CGMutablePath()
        path.move(to: CGPoint(x: bounds.minX + w * 0.5, y: bounds.minY + h * 0.27))
        path.addLine(to: CGPoint(x: bounds.minX + w * 0.5, y: bounds.minY + h * 0.56))
        path.move(to: CGPoint(x: bounds.minX + w * 0.5, y: bounds.minY + h * 0.72))
        path.addLine(to: CGPoint(x: bounds.minX + w * 0.5, y: bounds.minY + h * 0.73))
        return path
    }
}

/// Attaches the transformation to the layer. A pill diameter of 0 or less
/// makes the pill as tall as the control. Main thread only.
@_cdecl("apsk_effect_shape_transformation_attach")
public func apskEffectShapeTransformationAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ pillDiameter: Double,
    _ restCornerRadius: Double,
    _ popsOnSuccess: Int32,
    _ morphResponse: Double, _ morphDampingFraction: Double,
    _ fadeSeconds: Double, _ restFadeSeconds: Double,
    _ sx1: Double, _ sy1: Double, _ sx2: Double, _ sy2: Double,
    _ ox1: Double, _ oy1: Double, _ ox2: Double, _ oy2: Double,
    _ reducedMotionSeconds: Double,
    _ drawResponse: Double, _ drawDampingFraction: Double,
    _ successLight: UnsafePointer<Double>, _ successDark: UnsafePointer<Double>,
    _ errorLight: UnsafePointer<Double>, _ errorDark: UnsafePointer<Double>
) {
    let timing = APSKShapeTransformation.Timing(
        morphResponse: morphResponse, morphDampingFraction: morphDampingFraction,
        fadeSeconds: fadeSeconds, restFadeSeconds: restFadeSeconds,
        standardCurve: [sx1, sy1, sx2, sy2].map { Float($0) },
        outCurve: [ox1, oy1, ox2, oy2].map { Float($0) },
        reducedMotionSeconds: reducedMotionSeconds,
        drawResponse: drawResponse, drawDampingFraction: drawDampingFraction
    )
    // Each color is four sRGB components (red, green, blue, alpha).
    func color(_ c: UnsafePointer<Double>) -> CGColor { CGColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3]) }
    let colors = APSKShapeTransformation.ResultColors(
        successLight: color(successLight), successDark: color(successDark),
        errorLight: color(errorLight), errorDark: color(errorDark))
    let effect = APSKShapeTransformation(
        pillDiameter: pillDiameter > 0 ? CGFloat(pillDiameter) : nil,
        restCornerRadius: CGFloat(restCornerRadius),
        popsOnSuccess: popsOnSuccess != 0,
        timing: timing,
        colors: colors
    )
    APSKEffectHost.attach(effect, named: APSKShapeTransformation.effectName, to: APSKEffectHost.layer(from: layerPointer))
}

private func apskShapeTransformation(on layerPointer: UnsafeMutableRawPointer) -> APSKShapeTransformation? {
    let layer = APSKEffectHost.layer(from: layerPointer)
    return APSKEffectHost.effect(named: APSKShapeTransformation.effectName, on: layer) as? APSKShapeTransformation
}

/// The shape the transformation's mask shows (0 full, 1 pill), or -1 when
/// none is attached. Main thread only; used by specs and the gates.
@_cdecl("apsk_effect_shape_transformation_shape")
public func apskEffectShapeTransformationShape(_ layerPointer: UnsafeMutableRawPointer) -> Int32 {
    apskShapeTransformation(on: layerPointer)?.shape.rawValue ?? -1
}

/// The width of the mask's model path in points (the full surface at rest,
/// the circle's diameter as a pill), or -1 when none is attached. Main
/// thread only; used by specs and the gates.
@_cdecl("apsk_effect_shape_transformation_mask_width")
public func apskEffectShapeTransformationMaskWidth(_ layerPointer: UnsafeMutableRawPointer) -> Double {
    guard let effect = apskShapeTransformation(on: layerPointer) else { return -1 }
    return Double(effect.maskModelWidth)
}

/// The glyph the cap shows (0 none, 1 check, 2 error), or -1 when none is
/// attached. Main thread only; used by specs and the gates.
@_cdecl("apsk_effect_shape_transformation_glyph")
public func apskEffectShapeTransformationGlyph(_ layerPointer: UnsafeMutableRawPointer) -> Int32 {
    apskShapeTransformation(on: layerPointer)?.glyph.rawValue ?? -1
}

/// One timing argument Crystal passed at attach, read back so a spec can
/// hold it to the motion token: 0 the morph's response, 1 its damping
/// fraction, 2 the fade seconds, 3 the rest fade seconds, 4 the Reduce
/// Motion seconds, 5 the check's draw-in response, 6 its damping
/// fraction. -1 when none is attached or the index is unknown.
@_cdecl("apsk_effect_shape_transformation_timing")
public func apskEffectShapeTransformationTiming(_ layerPointer: UnsafeMutableRawPointer, _ index: Int32) -> Double {
    guard let timing = apskShapeTransformation(on: layerPointer)?.timing else { return -1 }
    switch index {
    case 0: return timing.morphResponse
    case 1: return timing.morphDampingFraction
    case 2: return timing.fadeSeconds
    case 3: return timing.restFadeSeconds
    case 4: return timing.reducedMotionSeconds
    case 5: return timing.drawResponse
    case 6: return timing.drawDampingFraction
    default: return -1
    }
}
