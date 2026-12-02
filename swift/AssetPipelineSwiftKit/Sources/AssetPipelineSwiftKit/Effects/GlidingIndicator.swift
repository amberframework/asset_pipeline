// GlidingIndicator — one pill that glides from item to item behind a
// control's selection: the gliding segmented control (survey row 55), and
// later tabs and other selection rows. The pill is one layer; a move
// springs its bounds, position and corner radius on the render server.

import Foundation
import QuartzCore

/// A pill layer that moves to a new frame with `spring-snappy`. Its first
/// placement is unanimated, so a control mounts with the pill already in
/// place. Main thread only.
public final class APSKGlidingIndicator {
    /// The animation keys of a glide, one per animated property.
    public static let boundsKey = "apsk.glide.bounds"
    public static let positionKey = "apsk.glide.position"
    public static let cornerRadiusKey = "apsk.glide.cornerRadius"

    /// The pill.
    public let layer: CALayer
    /// The spring a glide uses (`spring-snappy` unless a caller changes it).
    public var spring: APSKMotionSpring = AssetPipelineMotion.springSnappy
    /// Whether Reduce Motion is on, read at each move. Tests replace it.
    public var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }
    /// Whether the pill has been placed once.
    public private(set) var isPlaced = false

    public init() {
        layer = CALayer()
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.masksToBounds = false
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        layer.actions?["cornerRadius"] = NSNull()
        layer.actions?["backgroundColor"] = NSNull()
        layer.actions?["opacity"] = NSNull()
    }

    /// Adds the pill to *host*, under *below* when given (so the items'
    /// text draws over it), else on top.
    public func install(in host: CALayer, below sibling: CALayer?) {
        if let sibling, sibling.superlayer === host {
            host.insertSublayer(layer, below: sibling)
        } else {
            host.addSublayer(layer)
        }
    }

    /// Moves the pill to *frame* (in the host's coordinates) with
    /// *cornerRadius*. The first move, and any move with `animated` false,
    /// jumps. Otherwise bounds, position and corner radius spring from where
    /// the pill is now (its presentation values, so a glide that starts
    /// mid-flight carries on without a jump). With Reduce Motion on the pill
    /// jumps and the host cross-fades over 100 ms: a fade on the host, not
    /// the pill, because the pill's own fade would not show it leaving its
    /// old place.
    public func move(to frame: CGRect, cornerRadius: CGFloat, animated: Bool = true) {
        let bounds = CGRect(origin: .zero, size: frame.size)
        let position = CGPoint(x: frame.midX, y: frame.midY)
        let shown = layer.presentation() ?? layer
        let fromBounds = shown.bounds
        let fromPosition = shown.position
        let fromRadius = shown.cornerRadius

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.bounds = bounds
        layer.position = position
        layer.cornerRadius = cornerRadius
        CATransaction.commit()

        let animates = animated && isPlaced
        isPlaced = true
        guard animates else {
            removeGlide()
            return
        }
        guard !reducesMotion() else {
            removeGlide()
            (layer.superlayer ?? layer).add(APSKEffectEnvironment.reducedMotionCrossFade(), forKey: kCATransition)
            return
        }
        add(keyPath: "bounds", from: NSValue(rect: fromBounds), to: NSValue(rect: bounds), key: Self.boundsKey)
        add(keyPath: "position", from: NSValue(point: fromPosition), to: NSValue(point: position), key: Self.positionKey)
        add(keyPath: "cornerRadius", from: fromRadius, to: cornerRadius, key: Self.cornerRadiusKey)
    }

    /// Sets the pill's fill at once. A selection's color changes belong to
    /// the items' text; the pill keeps one color.
    public func setColor(_ color: CGColor?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = color
        CATransaction.commit()
    }

    /// Shows or hides the pill at once (hidden while nothing is selected).
    public func setVisible(_ visible: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = visible ? 1 : 0
        CATransaction.commit()
    }

    private func add(keyPath: String, from: Any, to: Any, key: String) {
        let animation = APSKEffectSpring.animation(keyPath: keyPath, response: spring.response,
                                                   dampingFraction: spring.dampingFraction)
        animation.fromValue = from
        animation.toValue = to
        layer.add(animation, forKey: key)
    }

    private func removeGlide() {
        for key in [Self.boundsKey, Self.positionKey, Self.cornerRadiusKey] {
            layer.removeAnimation(forKey: key)
        }
    }
}

#if canImport(UIKit)
import UIKit

private extension NSValue {
    convenience init(rect: CGRect) { self.init(cgRect: rect) }
    convenience init(point: CGPoint) { self.init(cgPoint: point) }
}
#endif
