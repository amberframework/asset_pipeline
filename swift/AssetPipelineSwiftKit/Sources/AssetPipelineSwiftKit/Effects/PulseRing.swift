// PulseRing — a ring that grows out of the host and fades, on a loop: the
// pulsing status dot (survey row 30). The ring copies the host's fill and
// corner radius, so a round dot sends out a round ring. One animation group
// (scale and opacity) that the render server plays.

import Foundation
import QuartzCore
#if canImport(AppKit)
import AppKit
#endif

/// A ring that grows out of the host to `ringScale` times its size while it
/// fades from 0.7 to 0, every `period` seconds.
public final class APSKPulseRing: APSKBusyLoopEffect {
    public static let animationKey = "apsk.pulse-ring"

    public let period: CFTimeInterval
    public let ringScale: Double
    public let timing: CAMediaTimingFunction
    /// The ring's color; nil copies the host's fill.
    public let color: CGColor?
    public private(set) var loop: APSKBusyLoop?
    public private(set) var ringLayer: CALayer?

    private let trigger: APSKBusyLoop.Trigger
    private let holdBusyMin: CFTimeInterval
    private let follower = APSKEffectLayerFollower()
    private weak var hostLayer: CALayer?
    private var hostClippedBefore = false

    public init(period: CFTimeInterval, ringScale: Double, timing: CAMediaTimingFunction, trigger: APSKBusyLoop.Trigger, holdBusyMin: CFTimeInterval, color: CGColor? = nil) {
        self.color = color
        self.period = period
        self.ringScale = ringScale
        self.timing = timing
        self.trigger = trigger
        self.holdBusyMin = holdBusyMin
    }

    public func attach(to layer: CALayer) {
        // The ring grows past the host, so the host must not clip it. An
        // AppKit view clips its layer unless told otherwise.
        hostLayer = layer
        hostClippedBefore = APSKPulseRing.clipsContent(of: layer)
        APSKPulseRing.setClipsContent(false, of: layer)
        let ring = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: ring)
        ring.backgroundColor = color ?? layer.backgroundColor
        ring.cornerRadius = layer.cornerRadius
        ring.opacity = 0
        // Weak: the layer owns this effect (through its effect stack).
        follower.onResize = { [weak ring, weak layer] bounds in
            guard let ring, let layer else { return }
            ring.cornerRadius = min(layer.cornerRadius, min(bounds.width, bounds.height) / 2)
        }
        follower.add(ring, to: layer)
        ringLayer = ring

        let period = self.period
        let ringScale = self.ringScale
        let timing = self.timing
        let loop = APSKBusyLoop(
            trigger: trigger,
            holdBusyMin: holdBusyMin,
            start: { [weak ring] in
                let scale = CABasicAnimation(keyPath: "transform.scale")
                scale.fromValue = 1.0
                scale.toValue = ringScale
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0.7
                fade.toValue = 0.0
                let group = APSKBusyLoop.repeatingGroup([scale, fade], duration: period)
                group.timingFunction = timing
                ring?.add(group, forKey: APSKPulseRing.animationKey)
            },
            stop: { [weak ring] in
                ring?.removeAnimation(forKey: APSKPulseRing.animationKey)
            }
        )
        self.loop = loop
        loop.attached()
    }

    public func detach() {
        loop?.detached()
        loop = nil
        if let hostLayer, hostClippedBefore {
            APSKPulseRing.setClipsContent(true, of: hostLayer)
        }
        hostLayer = nil
        follower.onResize = nil
        follower.removeAll()
        ringLayer = nil
    }

    public func apply(state: APSKEffectState) {
        loop?.apply(state: state)
    }

    /// Whether the host (its AppKit view, where it has one) clips its content.
    static func clipsContent(of layer: CALayer) -> Bool {
        #if canImport(AppKit)
        if let view = layer.delegate as? NSView {
            return view.clipsToBounds
        }
        #endif
        return layer.masksToBounds
    }

    /// Sets whether the host clips its content, through its AppKit view where
    /// it has one (AppKit would otherwise set the layer back).
    static func setClipsContent(_ clips: Bool, of layer: CALayer) {
        #if canImport(AppKit)
        if let view = layer.delegate as? NSView {
            view.clipsToBounds = clips
        }
        #endif
        layer.masksToBounds = clips
    }
}

/// Attaches the pulse ring. The curve is its four cubic Bézier control
/// points (the `ease-out` token). Main thread only.
@_cdecl("apsk_effect_pulse_ring_attach")
public func apskEffectPulseRingAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ period: Double,
    _ ringScale: Double,
    _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double,
    _ rawTrigger: Int32,
    _ holdBusyMin: Double,
    _ hasColor: Int32, _ r: Double, _ g: Double, _ b: Double, _ a: Double
) {
    let effect = APSKPulseRing(
        period: period,
        ringScale: ringScale,
        timing: CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2)),
        trigger: APSKBusyLoop.Trigger(rawValue: rawTrigger) ?? .whileShown,
        holdBusyMin: holdBusyMin,
        color: hasColor == 1 ? CGColor(red: r, green: g, blue: b, alpha: a) : nil
    )
    APSKEffectHost.attach(effect, named: "pulse-ring", to: APSKEffectHost.layer(from: layerPointer))
}

