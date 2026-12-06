// StrokeDraw — a stroke that draws itself in and out, the shared machinery
// behind the drawn check mark (survey row 51), the icon draw-in and any
// effect that reveals a path like a pen.
//
// A stroke is a `CAShapeLayer` whose `strokeEnd` moves between 0 and 1, the
// native twin of the web's `stroke-dashoffset` from the path length to 0.
// The motion runs on Core Animation's render server: nothing here ticks per
// frame.
//
// Two ways to time the motion, both from the motion tokens:
//
// * `.spring(spring)` plays the spring itself (`CASpringAnimation`, mass 1,
//   stiffness (2π / response)², damping 4π × damping fraction / response),
//   running until it settles, as design guide section 4.3 says layers play
//   springs.
// * `.springCurve(spring, within:)` plays the spring's curve fitted into a
//   fixed window, for a motion the timing table holds to a window: the check
//   mark draws in within the 240 ms success window. (Its undraw after a
//   failure is `ease-out` over the 420 ms revert window, which stays visibly
//   in motion past 300 ms.) The curve is the spring's step response sampled
//   at the same 21 evenly spaced points as the web's `linear()` token, and
//   the web plays that same `linear()` over the same window, so both draw
//   the same stroke at every moment.
//
// Under Reduce Motion (design guide section 1.6) the stroke does not move:
// it jumps to its end and cross-fades over 100 ms.

import Foundation
import QuartzCore

/// How a stroke's draw-in or undraw is timed.
public enum APSKStrokeDrawTiming: Equatable {
    /// The spring itself, until it settles.
    case spring(APSKMotionSpring)
    /// The spring's curve fitted into `within` seconds.
    case springCurve(APSKMotionSpring, within: CFTimeInterval)
    /// A cubic Bézier curve over `duration` seconds.
    case curve(APSKMotionCurve, duration: CFTimeInterval)

    /// The drawn check mark's draw-in: `spring-smooth` within the
    /// `duration-base` (240 ms) success window.
    public static let checkMarkDrawIn = APSKStrokeDrawTiming.springCurve(
        AssetPipelineMotion.springSmooth, within: AssetPipelineMotion.durationBase)

    /// The drawn check mark's undraw after a failed action: `ease-out` over
    /// the `duration-slow` (420 ms) revert window. It starts at once and is
    /// still moving at 300 ms (90 % of the way at 311 ms), so the person sees
    /// the value go back (design guide section 2.4). `spring-smooth` fitted
    /// into the window would look finished by 170 ms.
    public static let checkMarkUndraw = APSKStrokeDrawTiming.curve(
        AssetPipelineMotion.easeOut, duration: AssetPipelineMotion.durationSlow)

    /// How far the motion has gone `time` seconds after it starts, from 0
    /// to 1 (the spring may pass 1 briefly). Specs and gates read it to
    /// check how a motion looks at a moment, not only how long it lasts.
    public func progress(at time: CFTimeInterval) -> Double {
        switch self {
        case .spring(let spring):
            return APSKEffectSpring.position(at: time, response: spring.response, dampingFraction: spring.dampingFraction)
        case .springCurve(let spring, let within):
            let fraction = min(max(time / within, 0), 1)
            return APSKEffectSpring.position(at: fraction * spring.settleDuration, response: spring.response,
                                             dampingFraction: spring.dampingFraction)
        case .curve(let curve, let duration):
            return APSKStrokeDrawTiming.value(of: curve, at: min(max(time / duration, 0), 1))
        }
    }

    /// The cubic Bézier `curve`'s output at input `x` (0 to 1), as CSS
    /// `cubic-bezier()` computes it.
    static func value(of curve: APSKMotionCurve, at x: Double) -> Double {
        var low = 0.0
        var high = 1.0
        for _ in 0..<60 {
            let t = (low + high) / 2
            let curveX = 3 * (1 - t) * (1 - t) * t * curve.x1 + 3 * (1 - t) * t * t * curve.x2 + t * t * t
            if curveX < x { low = t } else { high = t }
        }
        let t = (low + high) / 2
        return 3 * (1 - t) * (1 - t) * t * curve.y1 + 3 * (1 - t) * t * t * curve.y2 + t * t * t
    }

    /// How long the motion lasts on screen, in seconds.
    public var duration: CFTimeInterval {
        switch self {
        case .spring(let spring): return spring.settleDuration
        case .springCurve(_, let within): return within
        case .curve(_, let duration): return duration
        }
    }
}

/// Moves shape layers' `strokeEnd` between 0 and 1 on the render server.
public enum APSKStrokeDraw {
    /// The animation key a draw uses on each layer, so a new draw replaces
    /// the one in flight.
    public static let animationKey = "apsk.strokeDraw"

    /// Draws `layers` in (`toProgress` 1) or out (`toProgress` 0) from where
    /// they are on screen now, timed by `timing`. With `reduceMotion`, the
    /// strokes jump to `toProgress` and cross-fade over 100 ms.
    public static func draw(
        _ layers: [CAShapeLayer],
        to toProgress: CGFloat,
        timing: APSKStrokeDrawTiming,
        reduceMotion: Bool
    ) {
        for layer in layers {
            let fromProgress = (layer.presentation() ?? layer).strokeEnd
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.strokeEnd = toProgress
            CATransaction.commit()
            guard fromProgress != toProgress else { continue }
            if reduceMotion {
                layer.removeAnimation(forKey: animationKey)
                layer.add(APSKEffectEnvironment.reducedMotionCrossFade(), forKey: kCATransition)
                continue
            }
            layer.add(animation(from: fromProgress, to: toProgress, timing: timing), forKey: animationKey)
        }
    }

    /// The `strokeEnd` animation from `fromProgress` to `toProgress`.
    public static func animation(
        from fromProgress: CGFloat,
        to toProgress: CGFloat,
        timing: APSKStrokeDrawTiming
    ) -> CAAnimation {
        switch timing {
        case .spring(let spring):
            let animation = spring.makeAnimation(keyPath: "strokeEnd")
            animation.fromValue = fromProgress
            animation.toValue = toProgress
            // The spring is within 0.1 % of its end here, as on the web;
            // Core Animation's own settling time waits for a tighter bound.
            animation.duration = spring.settleDuration
            return animation
        case .springCurve(let spring, let within):
            let animation = CAKeyframeAnimation(keyPath: "strokeEnd")
            let samples = APSKEffectSpring.sampledCurve(spring)
            animation.values = samples.map { fromProgress + (toProgress - fromProgress) * CGFloat($0) }
            animation.keyTimes = samples.indices.map { NSNumber(value: Double($0) / Double(samples.count - 1)) }
            animation.calculationMode = .linear
            animation.duration = within
            return animation
        case .curve(let curve, let duration):
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = fromProgress
            animation.toValue = toProgress
            animation.duration = duration
            animation.timingFunction = curve.timingFunction
            return animation
        }
    }
}
