// PressSqueeze — a control shrinks a little while it is held and springs
// back when it is let go (survey row 56, at control scale).
//
// The squeeze scales the host's sublayers around the host's center through
// `sublayerTransform`, so the control's view keeps its frame and the layout
// never moves; the host layer's own `transform` and geometry stay AppKit's.
// The press and the release use two curves: the press starts in the
// transaction of the pointer-down on `spring-interactive`, so the first frame
// already shows it, and the release springs back on `spring-snappy`.
//
// Under Reduce Motion the control does not shrink: it dims to 85 % while held
// and fades back, each a 100 ms fade (design guide, section 1.6).

import Foundation
import QuartzCore

/// The press squeeze on one control.
public final class APSKPressSqueeze: APSKEffect {
    public static let effectName = "press-squeeze"
    static let animationKey = "apsk.press-squeeze"
    /// The opacity a held control dims to under Reduce Motion.
    static let reducedMotionOpacity: Float = 0.85

    public struct Spring {
        public let response: Double
        public let dampingFraction: Double

        public init(response: Double, dampingFraction: Double) {
            self.response = response
            self.dampingFraction = dampingFraction
        }
    }

    public let scale: CGFloat
    public let pressIn: Spring
    public let release: Spring
    public let reducedMotionSeconds: CFTimeInterval

    public private(set) weak var hostLayer: CALayer?
    /// Whether the control is squeezed (held) now.
    public private(set) var isSqueezed = false
    /// The scale the model shows now: `scale` while held, 1 at rest.
    public var currentScale: CGFloat { isSqueezed && !dimsInstead ? scale : 1 }

    private var dimsInstead = false
    private var opacityBeforeDim: Float = 1

    public init(scale: CGFloat, pressIn: Spring, release: Spring, reducedMotionSeconds: CFTimeInterval) {
        self.scale = scale
        self.pressIn = pressIn
        self.release = release
        self.reducedMotionSeconds = reducedMotionSeconds
    }

    public func attach(to layer: CALayer) {
        hostLayer = layer
    }

    public func detach() {
        guard let layer = hostLayer else { return }
        layer.removeAnimation(forKey: Self.animationKey)
        if isSqueezed {
            if dimsInstead {
                layer.opacity = opacityBeforeDim
            } else {
                layer.sublayerTransform = CATransform3DIdentity
            }
        }
        isSqueezed = false
        hostLayer = nil
    }

    public func apply(state: APSKEffectState) {
        let held = state == .pressed
        guard held != isSqueezed, let layer = hostLayer else { return }
        isSqueezed = held
        if held { dimsInstead = APSKEffectEnvironment.isReduceMotionOn }
        if dimsInstead {
            dim(layer, held: held)
        } else {
            squeeze(layer, held: held)
        }
    }

    /// The transform that scales a layer's sublayers by `scale` around the
    /// center of its bounds. Core Animation applies `sublayerTransform`
    /// around the layer's anchor point, so the center's offset from the
    /// anchor is moved out and back.
    public static func squeezeTransform(scale: CGFloat, in layer: CALayer) -> CATransform3D {
        let bounds = layer.bounds
        let anchor = layer.anchorPoint
        let dx = bounds.width * (0.5 - anchor.x)
        let dy = bounds.height * (0.5 - anchor.y)
        var transform = CATransform3DMakeTranslation(dx, dy, 0)
        transform = CATransform3DScale(transform, scale, scale, 1)
        return CATransform3DTranslate(transform, -dx, -dy, 0)
    }

    private func squeeze(_ layer: CALayer, held: Bool) {
        let target = held ? Self.squeezeTransform(scale: scale, in: layer) : CATransform3DIdentity
        let from = layer.presentation()?.sublayerTransform ?? layer.sublayerTransform
        let spring = held ? pressIn : release
        let animation = APSKEffectSpring.animation(keyPath: "sublayerTransform", response: spring.response,
                                                   dampingFraction: spring.dampingFraction)
        animation.fromValue = NSValue(caTransform3D: from)
        animation.toValue = NSValue(caTransform3D: target)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayerTransform = target
        layer.add(animation, forKey: Self.animationKey)
        CATransaction.commit()
    }

    private func dim(_ layer: CALayer, held: Bool) {
        if held { opacityBeforeDim = layer.opacity }
        let target = held ? opacityBeforeDim * Self.reducedMotionOpacity : opacityBeforeDim
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
        fade.toValue = target
        fade.duration = reducedMotionSeconds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = target
        layer.add(fade, forKey: Self.animationKey)
        CATransaction.commit()
    }
}

/// Attaches the press squeeze to the layer. Main thread only.
@_cdecl("apsk_effect_press_squeeze_attach")
public func apskEffectPressSqueezeAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ scale: Double,
    _ pressInResponse: Double, _ pressInDampingFraction: Double,
    _ releaseResponse: Double, _ releaseDampingFraction: Double,
    _ reducedMotionSeconds: Double
) {
    let effect = APSKPressSqueeze(
        scale: CGFloat(scale),
        pressIn: .init(response: pressInResponse, dampingFraction: pressInDampingFraction),
        release: .init(response: releaseResponse, dampingFraction: releaseDampingFraction),
        reducedMotionSeconds: reducedMotionSeconds
    )
    APSKEffectHost.attach(effect, named: APSKPressSqueeze.effectName, to: APSKEffectHost.layer(from: layerPointer))
}

/// The press squeeze's model scale on the layer (1 at rest), or -1 when none
/// is attached. Main thread only; used by specs and the gates.
@_cdecl("apsk_effect_press_squeeze_scale")
public func apskEffectPressSqueezeScale(_ layerPointer: UnsafeMutableRawPointer) -> Double {
    let layer = APSKEffectHost.layer(from: layerPointer)
    guard let effect = APSKEffectHost.effect(named: APSKPressSqueeze.effectName, on: layer) as? APSKPressSqueeze else {
        return -1
    }
    return Double(effect.currentScale)
}

/// How many numbers `apsk_effect_press_squeeze_timing` writes.
let apskPressSqueezeTimingValueCount: Int32 = 6

/// Reads back what the press squeeze on the layer was attached with, in the
/// order the attach call takes it: the scale, press-in response and damping
/// fraction, release response and damping fraction, then the Reduce Motion
/// fade in seconds. Returns the count written (6), or 0 when none is
/// attached. Main thread only; specs use it to check what Crystal passed.
@_cdecl("apsk_effect_press_squeeze_timing")
public func apskEffectPressSqueezeTiming(_ layerPointer: UnsafeMutableRawPointer,
                                         _ out: UnsafeMutablePointer<Double>) -> Int32 {
    let layer = APSKEffectHost.layer(from: layerPointer)
    guard let effect = APSKEffectHost.effect(named: APSKPressSqueeze.effectName, on: layer) as? APSKPressSqueeze else {
        return 0
    }
    let values = [Double(effect.scale), effect.pressIn.response, effect.pressIn.dampingFraction,
                  effect.release.response, effect.release.dampingFraction, effect.reducedMotionSeconds]
    for (index, value) in values.enumerated() { out[index] = value }
    return apskPressSqueezeTimingValueCount
}
