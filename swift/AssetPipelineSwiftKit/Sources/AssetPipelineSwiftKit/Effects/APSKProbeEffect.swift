// APSKProbeEffect — an effect that draws nothing. Specs and the tap-latency
// lane attach it to measure what the effect seam itself costs, and to prove
// a Crystal effect reaches its Swift entry point.

import Foundation
import QuartzCore

/// An effect with no sublayers and no animations. It records the calls it
/// receives, so tests can see the seam deliver them.
public final class APSKProbeEffect: APSKEffect {
    public private(set) var attachCount = 0
    public private(set) var detachCount = 0
    public private(set) var reduceMotionChangeCount = 0
    public private(set) var lastState: APSKEffectState?
    public private(set) weak var attachedLayer: CALayer?

    public init() {}

    public func attach(to layer: CALayer) {
        attachCount += 1
        attachedLayer = layer
    }

    public func detach() {
        detachCount += 1
        attachedLayer = nil
    }

    public func apply(state: APSKEffectState) {
        lastState = state
    }

    public func reduceMotionDidChange(on layer: CALayer) {
        reduceMotionChangeCount += 1
    }
}

/// Attaches a probe effect named `cName` to the layer. Main thread only.
@_cdecl("apsk_effect_probe_attach")
public func apskEffectProbeAttach(_ layerPointer: UnsafeMutableRawPointer, _ cName: UnsafePointer<CChar>) {
    APSKEffectHost.attach(
        APSKProbeEffect(),
        named: String(cString: cName),
        to: APSKEffectHost.layer(from: layerPointer)
    )
}

/// An effect that tints its control a different shade in each state, so
/// the tap-latency lane can see each state arrive on screen (the hover
/// row's first changed pixel) and time its motion. Each change fades over
/// `duration-fast` on `ease-out`; under Reduce Motion, over the 100 ms
/// cross-fade. It is a lane instrument, not a look an app ships.
public final class APSKStateProbeEffect: APSKEffect {
    private let tint = CALayer()
    private let follower = APSKEffectLayerFollower()
    public private(set) var shownState: APSKEffectState = .rest

    public init() {
        APSKEffectLayers.disableImplicitAnimations(on: tint)
        tint.actions?["backgroundColor"] = NSNull()
    }

    /// The tint's opacity in each state: every state a different amount of
    /// gray over the control.
    static func tintAlpha(for state: APSKEffectState) -> CGFloat {
        CGFloat(state.rawValue) * 0.035
    }

    public func attach(to layer: CALayer) {
        follower.add(tint, to: layer)
        tint.backgroundColor = Self.tintColor(for: shownState)
    }

    public func detach() {
        tint.removeAllAnimations()
        follower.removeAll()
    }

    public func apply(state: APSKEffectState) {
        guard state != shownState else { return }
        let from = Self.tintColor(for: shownState)
        let to = Self.tintColor(for: state)
        shownState = state
        let fade = CABasicAnimation(keyPath: "backgroundColor")
        fade.fromValue = from
        fade.toValue = to
        if APSKEffectEnvironment.isReduceMotionOn {
            fade.duration = AssetPipelineMotion.durationReducedMotion
            fade.timingFunction = AssetPipelineMotion.easeStandard.timingFunction
        } else {
            fade.duration = AssetPipelineMotion.durationFast
            fade.timingFunction = AssetPipelineMotion.easeOut.timingFunction
        }
        tint.backgroundColor = to
        tint.add(fade, forKey: "apsk-state-probe-fade")
    }

    private static func tintColor(for state: APSKEffectState) -> CGColor {
        CGColor(gray: 0.5, alpha: tintAlpha(for: state))
    }
}

/// Attaches a state probe effect named `cName` to the layer. Main thread
/// only.
@_cdecl("apsk_effect_state_probe_attach")
public func apskEffectStateProbeAttach(_ layerPointer: UnsafeMutableRawPointer, _ cName: UnsafePointer<CChar>) {
    APSKEffectHost.attach(
        APSKStateProbeEffect(),
        named: String(cString: cName),
        to: APSKEffectHost.layer(from: layerPointer)
    )
}
