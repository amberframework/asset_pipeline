// Stagger — motion that steps by position (survey row 49): the staggered
// entrance of a stack's children (`APSKStaggeredEntrance`, one
// `stagger-step` apart) and the dot ring spinner (`APSKDotRing`, one
// `CAReplicatorLayer` that delays each copy of one dot). Both are played by
// the render server; the entrance sets each child's `beginTime` once.

import Foundation
import QuartzCore

/// The children of the host fade in and rise `offset` points, each `step`
/// seconds after the one before, once, when the effect is attached. Under
/// Reduce Motion every child cross-fades in together over 150 ms.
public final class APSKStaggeredEntrance: APSKEffect {
    public static let animationKey = "apsk.staggered-entrance"

    public let step: CFTimeInterval
    public let duration: CFTimeInterval
    public let offset: Double
    public let timing: CAMediaTimingFunction
    /// The children animated by the last attach, in order.
    public private(set) var animatedLayers: [CALayer] = []

    public init(step: CFTimeInterval, duration: CFTimeInterval, offset: Double, timing: CAMediaTimingFunction) {
        self.step = step
        self.duration = duration
        self.offset = offset
        self.timing = timing
    }

    /// The direction "down" in the host's sublayer space: Core Animation is
    /// y-down on iOS and in a flipped AppKit view, y-up otherwise.
    static func downSign(for layer: CALayer) -> Double {
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        return 1
        #else
        return layer.contentsAreFlipped() || layer.isGeometryFlipped ? 1 : -1
        #endif
    }

    public func attach(to layer: CALayer) {
        let children = layer.sublayers ?? []
        animatedLayers = children
        let now = CACurrentMediaTime()
        let reduced = APSKEffectEnvironment.isReduceMotionOn
        let rise = offset * Self.downSign(for: layer)
        for (index, child) in children.enumerated() {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.0
            fade.toValue = Double(child.opacity)
            let animation: CAAnimation
            if reduced {
                fade.duration = APSKEffectEnvironment.reducedMotionCrossFadeDuration
                fade.beginTime = now
                animation = fade
            } else {
                let move = CABasicAnimation(keyPath: "transform.translation.y")
                move.fromValue = rise
                move.toValue = 0.0
                let group = CAAnimationGroup()
                group.animations = [fade, move]
                group.duration = duration
                group.timingFunction = timing
                group.beginTime = now + Double(index) * step
                animation = group
            }
            animation.fillMode = .backwards
            child.add(animation, forKey: Self.animationKey)
        }
    }

    public func detach() {
        for child in animatedLayers {
            child.removeAnimation(forKey: Self.animationKey)
        }
        animatedLayers = []
    }
}

/// A ring of `dotCount` dots that light up in turn, one turn per `period`.
/// One dot layer inside a `CAReplicatorLayer`: each copy is turned by one
/// step and starts `period / dotCount` after the one before. A spinner, so
/// it keeps turning under Reduce Motion.
public final class APSKDotRing: APSKBusyLoopEffect {
    public static let animationKey = "apsk.dot-ring"

    public let period: CFTimeInterval
    public let dotCount: Int
    public let dotDiameter: Double
    public let color: CGColor
    public private(set) var loop: APSKBusyLoop?
    public private(set) var replicatorLayer: CAReplicatorLayer?

    private let follower = APSKEffectLayerFollower()

    public init(period: CFTimeInterval, dotCount: Int, dotDiameter: Double, color: CGColor) {
        self.period = period
        self.dotCount = dotCount
        self.dotDiameter = dotDiameter
        self.color = color
    }

    public func attach(to layer: CALayer) {
        let count = max(dotCount, 1)
        let replicator = APSKEffectLayers.replicatorLayer(
            instanceCount: count,
            instanceDelay: period / Double(count),
            instanceTransform: CATransform3DMakeRotation(2 * .pi / CGFloat(count), 0, 0, 1)
        )
        let dot = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: dot)
        dot.backgroundColor = color
        dot.cornerRadius = dotDiameter / 2
        dot.opacity = 0.2
        replicator.addSublayer(dot)
        let diameter = dotDiameter
        follower.onResize = { [weak dot] bounds in
            dot?.frame = CGRect(x: bounds.midX - diameter / 2, y: 0, width: diameter, height: diameter)
        }
        follower.add(replicator, to: layer)
        replicatorLayer = replicator

        let period = self.period
        let loop = APSKBusyLoop(
            trigger: .whileShown,
            holdBusyMin: 0,
            continuesUnderReduceMotion: true,
            start: { [weak dot] in
                let fade = APSKBusyLoop.repeating("opacity", from: 1.0, to: 0.2, duration: period)
                // Start a turn in the past, so every copy is mid-cycle at
                // once instead of the ring opening dim.
                fade.beginTime = CACurrentMediaTime() - period
                dot?.add(fade, forKey: APSKDotRing.animationKey)
            },
            stop: { [weak dot] in
                dot?.removeAnimation(forKey: APSKDotRing.animationKey)
            }
        )
        self.loop = loop
        loop.attached()
    }

    public func detach() {
        loop?.detached()
        loop = nil
        follower.onResize = nil
        follower.removeAll()
        replicatorLayer = nil
    }
}

/// Attaches the staggered entrance. The curve is its four cubic Bézier
/// control points (the `ease-out` token). Main thread only.
@_cdecl("apsk_effect_staggered_entrance_attach")
public func apskEffectStaggeredEntranceAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ step: Double,
    _ duration: Double,
    _ offset: Double,
    _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double
) {
    let effect = APSKStaggeredEntrance(
        step: step,
        duration: duration,
        offset: offset,
        timing: CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2))
    )
    APSKEffectHost.attach(effect, named: "staggered-entrance", to: APSKEffectHost.layer(from: layerPointer))
}

/// Attaches the dot ring. Main thread only.
@_cdecl("apsk_effect_dot_ring_attach")
public func apskEffectDotRingAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ period: Double,
    _ dotCount: Int32,
    _ dotDiameter: Double,
    _ red: Double, _ green: Double, _ blue: Double, _ alpha: Double
) {
    let effect = APSKDotRing(
        period: period,
        dotCount: Int(dotCount),
        dotDiameter: dotDiameter,
        color: CGColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    )
    APSKEffectHost.attach(effect, named: "dot-ring", to: APSKEffectHost.layer(from: layerPointer))
}

// A list may finish loading many rows at once. Cap the delay at one fast
// interval, so even the last row is visible within two fast intervals.
enum APSKReveal {
    static func fade(position: UInt32, reduced: Bool, now: CFTimeInterval) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0
        animation.timingFunction = AssetPipelineMotion.easeOut.timingFunction
        animation.fillMode = .backwards
        animation.duration = reduced ? AssetPipelineMotion.durationReducedMotion : AssetPipelineMotion.durationFast
        let delay = min(AssetPipelineMotion.durationFast, Double(position) * AssetPipelineMotion.staggerStep)
        animation.beginTime = now + (reduced ? 0 : delay)
        return animation
    }
}

@MainActor @_cdecl("apsk_reveal_content")
func revealContent(_ pointer: UnsafeMutableRawPointer, _ position: UInt32) {
    let view = Unmanaged<APSKPlatformView>.fromOpaque(pointer).takeUnretainedValue()
    #if os(macOS)
    view.wantsLayer = true
    guard let layer = view.layer else { return }
    #else
    let layer = view.layer
    #endif
    let fade = APSKReveal.fade(position: position, reduced: APSKEffectEnvironment.isReduceMotionOn,
                               now: layer.convertTime(CACurrentMediaTime(), from: nil))
    fade.toValue = layer.opacity
    layer.add(fade, forKey: "apsk.reveal")
}
