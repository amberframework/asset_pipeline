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
