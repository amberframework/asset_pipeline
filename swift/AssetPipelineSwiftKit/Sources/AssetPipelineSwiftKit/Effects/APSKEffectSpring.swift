// APSKEffectSpring — builds a Core Animation spring from the design guide's
// spring form (section 4.3): a response in seconds and a damping fraction,
// mass 1, stiffness (2π / response)², damping 4π × damping fraction /
// response. The token values come from the generated motion tokens; this
// builder only converts them.

import Foundation
import QuartzCore

/// Spring animations in the design guide's response and damping-fraction
/// form.
public enum APSKEffectSpring {
    /// The stiffness of a spring with mass 1 and this `response`.
    public static func stiffness(response: Double) -> Double {
        let angularFrequency = 2 * Double.pi / response
        return angularFrequency * angularFrequency
    }

    /// The damping of a spring with mass 1, this `response` and this
    /// `dampingFraction` (1 is critically damped).
    public static func damping(response: Double, dampingFraction: Double) -> Double {
        4 * Double.pi * dampingFraction / response
    }

    /// A spring animation on `keyPath`, whose duration is the time the
    /// spring takes to settle.
    public static func animation(
        keyPath: String,
        response: Double,
        dampingFraction: Double
    ) -> CASpringAnimation {
        let animation = CASpringAnimation(keyPath: keyPath)
        animation.mass = 1
        animation.stiffness = CGFloat(stiffness(response: response))
        animation.damping = CGFloat(damping(response: response, dampingFraction: dampingFraction))
        animation.initialVelocity = 0
        animation.duration = animation.settlingDuration
        return animation
    }

    /// The motion-token spring with this `response` and `dampingFraction`,
    /// for a spring that arrives from Crystal's tokens (an app's override
    /// of the motion scale reaches Swift this way).
    public static func motionSpring(response: Double, dampingFraction: Double) -> APSKMotionSpring {
        return APSKMotionSpring(
            response: response,
            dampingFraction: dampingFraction,
            stiffness: stiffness(response: response),
            damping: damping(response: response, dampingFraction: dampingFraction),
            settleDuration: settleDuration(response: response, dampingFraction: dampingFraction))
    }

    /// The time a spring with this `response` and `dampingFraction` takes to
    /// stay within 0.1 % of its target: the web's CSS duration for the same
    /// spring (the generator's `settle_seconds`, searched the same way).
    public static func settleDuration(response: Double, dampingFraction: Double) -> Double {
        let step = 0.0005
        var time = 4.0
        while time > 0, abs(position(at: time, response: response, dampingFraction: dampingFraction) - 1) < 0.001 {
            time -= step
        }
        return time + step
    }

    /// How far a spring with this `response` and `dampingFraction` has
    /// travelled toward its target `time` seconds after it starts from rest
    /// (0 at the start, 1 at the target; above 1 while it overshoots).
    public static func position(at time: Double, response: Double, dampingFraction: Double) -> Double {
        let naturalFrequency = 2 * Double.pi / response
        if dampingFraction >= 1 {
            return 1 - (1 + naturalFrequency * time) * exp(-naturalFrequency * time)
        }
        let dampedFrequency = naturalFrequency * (1 - dampingFraction * dampingFraction).squareRoot()
        let decay = exp(-dampingFraction * naturalFrequency * time)
        return 1 - decay * (cos(dampedFrequency * time)
            + (dampingFraction * naturalFrequency / dampedFrequency) * sin(dampedFrequency * time))
    }

    /// The spring's curve as `pointCount` evenly spaced samples over its
    /// settle time, from 0 to exactly 1: the same points the web's
    /// `linear()` token holds (`--ap-motion-spring-smooth` and the rest), so
    /// a keyframe animation over these values and the web's `linear()` over
    /// the same duration move alike.
    public static func sampledCurve(_ spring: APSKMotionSpring, pointCount: Int = 21) -> [Double] {
        let lastIndex = pointCount - 1
        return (0...lastIndex).map { index in
            if index == 0 { return 0 }
            if index == lastIndex { return 1 }
            let time = spring.settleDuration * Double(index) / Double(lastIndex)
            return position(at: time, response: spring.response, dampingFraction: spring.dampingFraction)
        }
    }
}
