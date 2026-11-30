// ShapeMorph — rounded rectangles whose four corners change on their own,
// and the spring that moves a shape layer from one to the next: the corner
// motion of the connected segmented control (survey row 17) and the split
// button (row 16).
//
// Core Animation interpolates a `path` only between paths with the same
// element sequence, so every path here has the same one (a move, four
// lines, four curves and a close), even where a corner's radius is 0. Any
// two shapes then morph point by point on the render server.

import Foundation
import QuartzCore

/// The radius of each corner of a rounded rectangle. "Top" is the rect's
/// minimum-y edge: the top in a flipped (y-down) layer, the bottom in an
/// unflipped one. The controls that use it keep top and bottom alike, so
/// only leading and trailing differ.
public struct APSKCornerRadii: Equatable, Sendable {
    public var topLeft: CGFloat
    public var topRight: CGFloat
    public var bottomRight: CGFloat
    public var bottomLeft: CGFloat

    public init(topLeft: CGFloat, topRight: CGFloat, bottomRight: CGFloat, bottomLeft: CGFloat) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    /// The same radius on all four corners.
    public static func uniform(_ radius: CGFloat) -> APSKCornerRadii {
        APSKCornerRadii(topLeft: radius, topRight: radius, bottomRight: radius, bottomLeft: radius)
    }

    /// One radius on the leading (left) corners and another on the
    /// trailing (right) corners, as the segment and split shapes use.
    public static func sides(leading: CGFloat, trailing: CGFloat) -> APSKCornerRadii {
        APSKCornerRadii(topLeft: leading, topRight: trailing, bottomRight: trailing, bottomLeft: leading)
    }

    /// Each radius kept between 0 and half the shorter side of *size*, so
    /// a radius larger than the shape draws a full round end instead of
    /// corners that cross.
    public func clamped(to size: CGSize) -> APSKCornerRadii {
        let limit = max(min(size.width, size.height) / 2, 0)
        func clamp(_ radius: CGFloat) -> CGFloat { min(max(radius, 0), limit) }
        return APSKCornerRadii(topLeft: clamp(topLeft), topRight: clamp(topRight),
                               bottomRight: clamp(bottomRight), bottomLeft: clamp(bottomLeft))
    }
}

/// Builds rounded-rectangle paths and morphs a shape layer between them.
/// Main thread only.
public enum APSKShapeMorph {
    /// The animation key `morph` uses when the caller names none.
    public static let defaultKey = "apsk.shape-morph"

    /// The control-point distance of a cubic Bézier quarter circle, as a
    /// fraction of the radius.
    static let quarterCircle: CGFloat = 0.552_284_75

    /// A rounded rectangle filling *rect* with *radii* (clamped to the
    /// rect). The element sequence is always the same, even for a radius of
    /// 0 (that corner's curve has zero length), so Core Animation can
    /// interpolate between any two of these paths.
    public static func path(in rect: CGRect, radii: APSKCornerRadii) -> CGPath {
        let r = radii.clamped(to: rect.size)
        let k = quarterCircle
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + r.topLeft, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r.topRight, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r.topRight),
                      control1: CGPoint(x: rect.maxX - r.topRight * (1 - k), y: rect.minY),
                      control2: CGPoint(x: rect.maxX, y: rect.minY + r.topRight * (1 - k)))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r.bottomRight))
        path.addCurve(to: CGPoint(x: rect.maxX - r.bottomRight, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX, y: rect.maxY - r.bottomRight * (1 - k)),
                      control2: CGPoint(x: rect.maxX - r.bottomRight * (1 - k), y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r.bottomLeft, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r.bottomLeft),
                      control1: CGPoint(x: rect.minX + r.bottomLeft * (1 - k), y: rect.maxY),
                      control2: CGPoint(x: rect.minX, y: rect.maxY - r.bottomLeft * (1 - k)))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r.topLeft))
        path.addCurve(to: CGPoint(x: rect.minX + r.topLeft, y: rect.minY),
                      control1: CGPoint(x: rect.minX, y: rect.minY + r.topLeft * (1 - k)),
                      control2: CGPoint(x: rect.minX + r.topLeft * (1 - k), y: rect.minY))
        path.closeSubpath()
        return path
    }

    /// Sets *layer*'s model path to *path* and springs to it from the path
    /// the layer shows now (its presentation path, so a morph that starts
    /// mid-flight continues from where the shape is, without a jump). With
    /// Reduce Motion on (read at each call) the shape takes the new path at
    /// once under the 100 ms cross-fade instead.
    ///
    /// Call it inside the event's own transaction: the spring is added to
    /// that transaction, so the first frame after the event already moves.
    public static func morph(
        _ layer: CAShapeLayer,
        to path: CGPath,
        response: Double,
        dampingFraction: Double,
        key: String = defaultKey,
        reducesMotion: Bool = APSKEffectEnvironment.isReduceMotionOn
    ) {
        let from = layer.presentation()?.path ?? layer.path
        setPathWithoutAnimation(layer, to: path)
        guard !reducesMotion else {
            crossFade(layer, key: key)
            return
        }
        guard let from, from != path else {
            layer.removeAnimation(forKey: key)
            return
        }
        let spring = APSKEffectSpring.animation(keyPath: "path", response: response, dampingFraction: dampingFraction)
        spring.fromValue = from
        spring.toValue = path
        layer.add(spring, forKey: key)
    }

    /// `morph` with a motion token's response and damping fraction.
    public static func morph(
        _ layer: CAShapeLayer,
        to path: CGPath,
        spring: APSKMotionSpring,
        key: String = defaultKey,
        reducesMotion: Bool = APSKEffectEnvironment.isReduceMotionOn
    ) {
        morph(layer, to: path, response: spring.response, dampingFraction: spring.dampingFraction,
              key: key, reducesMotion: reducesMotion)
    }

    /// The Reduce Motion form: any running morph stops, and the layer's
    /// change shows through a 100 ms fade (design guide, section 1.6).
    public static func crossFade(_ layer: CALayer, key: String = defaultKey) {
        layer.removeAnimation(forKey: key)
        layer.add(APSKEffectEnvironment.reducedMotionCrossFade(), forKey: kCATransition)
    }

    /// Sets the model path with implicit actions off, so only the morph's
    /// own animation (or none) moves the shape.
    public static func setPathWithoutAnimation(_ layer: CAShapeLayer, to path: CGPath) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.path = path
        CATransaction.commit()
    }
}

/// Color changes on control layers: at once (a press, fully on screen in
/// the first frame) or over a curve (a release or a selection). Main thread
/// only.
public enum APSKLayerColorFade {
    /// Sets *layer*'s color at *keyPath* (`fillColor`, `backgroundColor`,
    /// `foregroundColor`) to *color*. With no *duration* the change is
    /// instant: any fade still running on that key is removed so it cannot
    /// cover the new color. With a *duration* the color fades from what the
    /// layer shows now over *curve*.
    public static func set(
        _ layer: CALayer,
        keyPath: String,
        to color: CGColor?,
        duration: CFTimeInterval? = nil,
        curve: CAMediaTimingFunction? = nil
    ) {
        let key = animationKey(for: keyPath)
        let from = layer.presentation()?.value(forKeyPath: keyPath) ?? layer.value(forKeyPath: keyPath)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setValue(color, forKeyPath: keyPath)
        CATransaction.commit()
        guard let duration else {
            layer.removeAnimation(forKey: key)
            return
        }
        let fade = CABasicAnimation(keyPath: keyPath)
        fade.fromValue = from
        fade.toValue = color
        fade.duration = duration
        fade.timingFunction = curve
        layer.add(fade, forKey: key)
    }

    /// The animation key a fade on *keyPath* runs under.
    public static func animationKey(for keyPath: String) -> String {
        "apsk.color.\(keyPath)"
    }
}
