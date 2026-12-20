// APSKEffectEnvironment — what an effect reads about the person's settings.
//
// Reduce Motion (design guide, section 1.6): deadlines and budgets stay the
// same; moves, scales and springs become a 150 ms cross-fade, a shimmer or
// pulse stops, and a spinner keeps turning. The platform reading lives in
// `../EffectsPlatform.swift` so this folder stays Foundation and QuartzCore
// only.

import Foundation
import QuartzCore

/// The person's motion settings, as effects read them. Main thread only.
public enum APSKEffectEnvironment {
    /// The cross-fade every move, scale and spring becomes under Reduce
    /// Motion: 150 ms (design guide, section 1.6).
    public static let reducedMotionCrossFadeDuration: CFTimeInterval = AssetPipelineMotion.durationReducedMotion

    /// Set by tests and the catalog to force Reduce Motion on or off; nil
    /// reads the platform setting. Changing it tells every attached effect.
    public static var reduceMotionOverride: Bool? {
        didSet {
            if reduceMotionOverride != oldValue {
                APSKEffectHost.reduceMotionDidChange()
            }
        }
    }

    private static var isObservingReduceMotion = false

    /// Whether Reduce Motion is on now.
    public static var isReduceMotionOn: Bool {
        reduceMotionOverride ?? APSKEffectPlatform.isReduceMotionOn()
    }

    /// The transition an effect uses in place of a move under Reduce Motion:
    /// a fade over `reducedMotionCrossFadeDuration`.
    public static func reducedMotionCrossFade() -> CATransition {
        let transition = CATransition()
        transition.type = .fade
        transition.duration = reducedMotionCrossFadeDuration
        return transition
    }

    /// Starts listening for Reduce Motion changes, once per process. The
    /// effect host calls it on the first attach.
    static func startObservingReduceMotion() {
        guard !isObservingReduceMotion else { return }
        isObservingReduceMotion = true
        APSKEffectPlatform.observeReduceMotionChanges {
            guard reduceMotionOverride == nil else { return }
            APSKEffectHost.reduceMotionDidChange()
        }
    }
}
