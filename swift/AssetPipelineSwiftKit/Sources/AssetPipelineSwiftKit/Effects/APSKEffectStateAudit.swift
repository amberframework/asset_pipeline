// APSKEffectStateAudit — delivers a control state to the effects on a layer,
// and lets the tap-latency lane watch the delivery.
//
// The lane (spec/native_macos/latency/) installs two C listeners:
//
//   state    called after each delivery, with the layer and the state; the
//            lane marks it and reads, for example, how long busy stayed on
//            screen (`busy_min_hold_ms`)
//   motion   called for each animation an effect started for that state,
//            with how long its motion lasts; the lane compares it with the
//            motion tokens (`motion_duration_error_ms`)
//
// With no listener installed, a delivery is one call per effect. The motion
// audit walks the layer's sublayers before and after the delivery, so it
// runs only while the lane listens.

import Foundation
import QuartzCore

/// The lane's view of effect state deliveries. Main thread only.
public enum APSKEffectStateAudit {
    /// Called after a state is delivered: the layer (+0) and the state's raw
    /// value.
    public typealias StateListener = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    /// Called for each animation an effect started for a state: the layer
    /// (+0), the state's raw value, and the motion's length in seconds.
    public typealias MotionListener = @convention(c) (UnsafeMutableRawPointer, Int32, Double) -> Void

    public static var stateListener: StateListener?
    public static var motionListener: MotionListener?

    /// The most sublayers the motion audit reads under one layer.
    static let auditedLayerLimit = 256
    /// A spring's motion ends when it stays within this fraction of its
    /// target: 0.1 %, the same rule as the web's `linear()` springs.
    static let springSettleTolerance = 0.001

    /// Sends `state` to `effects`, then tells the listeners.
    static func deliver(_ state: APSKEffectState, to effects: [APSKEffect], on layer: CALayer?) {
        guard let layer, stateListener != nil || motionListener != nil else {
            for effect in effects { effect.apply(state: state) }
            return
        }
        let before = motionListener == nil ? [] : Set(finiteAnimations(under: layer).map(\.identity))
        for effect in effects { effect.apply(state: state) }
        let layerPointer = Unmanaged.passUnretained(layer).toOpaque()
        stateListener?(layerPointer, state.rawValue)
        guard let motionListener else { return }
        for started in finiteAnimations(under: layer) where !before.contains(started.identity) {
            motionListener(layerPointer, state.rawValue, started.seconds)
        }
    }

    /// One animation found on a layer: what tells it apart from the one
    /// before it under the same key, and how long its motion lasts.
    struct FoundAnimation {
        let identity: String
        let seconds: Double
    }

    /// The animations under `root` that end (not loops), each with its
    /// motion length.
    static func finiteAnimations(under root: CALayer) -> [FoundAnimation] {
        var found: [FoundAnimation] = []
        var pending: [CALayer] = [root]
        var visited = 0
        while let layer = pending.popLast(), visited < auditedLayerLimit {
            visited += 1
            for key in layer.animationKeys() ?? [] {
                guard let animation = layer.animation(forKey: key), let seconds = motionSeconds(of: animation) else { continue }
                // An animation added in this transaction has no begin time
                // yet; a running one has the time it started.
                let identity = "\(ObjectIdentifier(layer).hashValue) \(key) \(animation.beginTime) \(animation.duration)"
                found.append(FoundAnimation(identity: identity, seconds: seconds))
            }
            pending.append(contentsOf: layer.sublayers ?? [])
        }
        return found
    }

    /// How long `animation`'s motion lasts, or nil for a loop.
    static func motionSeconds(of animation: CAAnimation) -> Double? {
        if animation.repeatCount.isInfinite || animation.repeatDuration > 0 { return nil }
        let base: Double
        if let spring = animation as? CASpringAnimation {
            base = springSettleSeconds(mass: Double(spring.mass), stiffness: Double(spring.stiffness), damping: Double(spring.damping))
        } else {
            base = animation.duration
        }
        let repeats = animation.repeatCount > 0 ? Double(animation.repeatCount) : 1
        return base * repeats * (animation.autoreverses ? 2 : 1)
    }

    /// The parameters of one spring, the key of the settle-time memo.
    struct SpringForm: Hashable {
        let mass: Double
        let stiffness: Double
        let damping: Double
    }
    
    /// Settle times already worked out, per spring. The effects use a handful of
    /// spring tokens, so the memo stays small; it keeps the 20,000-step walk out
    /// of every press the lane measures.
    static var settleSecondsMemo: [SpringForm: Double] = [:]
    
    /// The time a spring's step response takes to stay within 0.1 % of its
    /// target (Core Animation's own `settlingDuration` uses a looser rule).
    /// Worked out once per spring and remembered.
    static func springSettleSeconds(mass: Double, stiffness: Double, damping: Double) -> Double {
        let form = SpringForm(mass: mass, stiffness: stiffness, damping: damping)
        if let known = settleSecondsMemo[form] { return known }
        let seconds = computeSpringSettleSeconds(mass: mass, stiffness: stiffness, damping: damping)
        settleSecondsMemo[form] = seconds
        return seconds
    }
    
    /// `springSettleSeconds` without the memo: walks the step response in
    /// 0.5 ms steps for up to 10 s.
    static func computeSpringSettleSeconds(mass: Double, stiffness: Double, damping: Double) -> Double {
        let omega = (stiffness / mass).squareRoot()
        let zeta = damping / (2 * (stiffness * mass).squareRoot())
        let step = 0.0005
        var lastOutside = 0.0
        var time = 0.0
        while time < 10 {
            let decay = exp(-zeta * omega * time)
            let position: Double
            if zeta < 1 {
                let dampedOmega = omega * (1 - zeta * zeta).squareRoot()
                position = 1 - decay * (cos(dampedOmega * time) + zeta * omega / dampedOmega * sin(dampedOmega * time))
            } else if zeta == 1 {
                position = 1 - decay * (1 + omega * time)
            } else {
                let root = (zeta * zeta - 1).squareRoot()
                let fast = -omega * (zeta - root)
                let slow = -omega * (zeta + root)
                position = 1 - (slow * exp(fast * time) - fast * exp(slow * time)) / (slow - fast)
            }
            if abs(1 - position) > springSettleTolerance { lastOutside = time }
            time += step
        }
        return lastOutside + step
    }
}

/// Installs the lane's state listener (NULL removes it).
@_cdecl("apsk_effect_set_state_listener")
public func apskEffectSetStateListener(_ listener: APSKEffectStateAudit.StateListener?) {
    APSKEffectStateAudit.stateListener = listener
}

/// Installs the lane's motion listener (NULL removes it).
@_cdecl("apsk_effect_set_motion_listener")
public func apskEffectSetMotionListener(_ listener: APSKEffectStateAudit.MotionListener?) {
    APSKEffectStateAudit.motionListener = listener
}
