// APSKEffectLayers — the layer building blocks effects share: a gradient
// layer, a shape layer, a replicator layer, and a follower that keeps an
// effect's layer the size of its host. All of them animate on Core
// Animation's render server; none adds per-frame work.

import Foundation
import QuartzCore

/// Builders for the layers effects are made of. Each returns a layer with
/// implicit animations off, so only the effect's own animations move it.
public enum APSKEffectLayers {
    /// A gradient layer. `kind` is `.axial`, `.radial` or `.conic`.
    public static func gradientLayer(
        colors: [CGColor],
        locations: [Double]? = nil,
        startPoint: CGPoint = CGPoint(x: 0, y: 0.5),
        endPoint: CGPoint = CGPoint(x: 1, y: 0.5),
        kind: CAGradientLayerType = .axial
    ) -> CAGradientLayer {
        let layer = CAGradientLayer()
        layer.colors = colors
        layer.locations = locations?.map { NSNumber(value: $0) }
        layer.startPoint = startPoint
        layer.endPoint = endPoint
        layer.type = kind
        disableImplicitAnimations(on: layer)
        return layer
    }

    /// A shape layer that strokes `path`. `strokeEnd` starts at 1; an effect
    /// that draws itself in animates it from 0.
    public static func shapeLayer(
        path: CGPath,
        strokeColor: CGColor,
        lineWidth: CGFloat,
        fillColor: CGColor? = nil
    ) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.path = path
        layer.strokeColor = strokeColor
        layer.fillColor = fillColor
        layer.lineWidth = lineWidth
        layer.lineCap = .round
        layer.lineJoin = .round
        disableImplicitAnimations(on: layer)
        return layer
    }

    /// A replicator layer that draws `instanceCount` copies of its sublayers,
    /// each moved by `instanceTransform` and started `instanceDelay` seconds
    /// after the one before.
    public static func replicatorLayer(
        instanceCount: Int,
        instanceDelay: CFTimeInterval = 0,
        instanceTransform: CATransform3D = CATransform3DIdentity
    ) -> CAReplicatorLayer {
        let layer = CAReplicatorLayer()
        layer.instanceCount = instanceCount
        layer.instanceDelay = instanceDelay
        layer.instanceTransform = instanceTransform
        disableImplicitAnimations(on: layer)
        return layer
    }

    /// Turns off the implicit animations Core Animation adds when a layer's
    /// frame, bounds, position, contents or path change.
    public static func disableImplicitAnimations(on layer: CALayer) {
        let none = NSNull()
        layer.actions = [
            "bounds": none, "position": none, "frame": none, "contents": none,
            "path": none, "hidden": none, "sublayers": none,
        ]
    }
}

/// Keeps a set of effect layers the same size as their host layer. It
/// observes the host's `bounds`, so it runs only when the control is laid
/// out again, never per frame.
public final class APSKEffectLayerFollower {
    private var observation: NSKeyValueObservation?
    private var followers: [CALayer] = []

    /// Called with the host's bounds after each follower is placed: once
    /// when the first follower is added, then each time the host is laid
    /// out again. An effect lays out layers that are not full-size here.
    public var onResize: ((CGRect) -> Void)?

    public init() {}

    deinit {
        observation?.invalidate()
    }

    /// Adds `follower` to `host` as a sublayer and keeps its frame equal to
    /// the host's bounds.
    public func add(_ follower: CALayer, to host: CALayer) {
        followers.append(follower)
        host.addSublayer(follower)
        follower.frame = host.bounds
        onResize?(host.bounds)
        if observation == nil {
            observation = host.observe(\.bounds, options: [.new]) { [weak self] observedHost, _ in
                self?.matchFrames(to: observedHost.bounds)
            }
        }
    }

    /// Removes every follower from its host and stops observing.
    public func removeAll() {
        observation?.invalidate()
        observation = nil
        for follower in followers {
            follower.removeFromSuperlayer()
        }
        followers.removeAll()
    }

    private func matchFrames(to bounds: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for follower in followers {
            follower.frame = bounds
        }
        onResize?(bounds)
        CATransaction.commit()
    }
}
