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
}
