// APSKEffectSurfaceHost — lets an effect draw a control's surface (its fill)
// while the control keeps its size, its label and its input handling.
//
// A control view adopts this protocol when it can stop drawing its own fill
// and draw only its label over a fill an effect paints underneath. The lit
// button (survey row 36) uses it: the AppKit button turns borderless, keeps
// its push-button size, and draws its title in the color the effect asks for.
// An effect finds the host through the layer's delegate (the view behind the
// layer on AppKit and UIKit).
//
// Foundation and QuartzCore only, like the rest of `Effects/`.

import Foundation
import QuartzCore

/// A control that can hand its surface to an effect. Main thread only.
public protocol APSKEffectSurfaceHost: AnyObject {
    /// The control's surface (its bezel), in the coordinates of the layer
    /// the effect is attached to.
    var effectSurfaceFrame: CGRect { get }

    /// Called after each layout pass that may have moved the surface; the
    /// effect re-reads `effectSurfaceFrame`. The host holds one callback.
    var onEffectSurfaceChange: (() -> Void)? { get set }

    /// The control stops drawing its own fill and draws its label in
    /// `foreground`, keeping its size.
    func effectDidTakeSurface(foreground: CGColor)

    /// The control draws its own fill again.
    func effectDidReleaseSurface()
}

/// Finds the surface host behind a layer.
public enum APSKEffectSurface {
    /// The surface host behind `layer`, if its view adopts the protocol.
    public static func host(of layer: CALayer) -> APSKEffectSurfaceHost? {
        layer.delegate as? APSKEffectSurfaceHost
    }
}

/// Geometry helpers for effects that draw "up" and "down" (light from above,
/// a sink on press) on a layer whose coordinates may be flipped.
public enum APSKEffectGeometry {
    /// Whether +y points down in `layer`'s own coordinates (the space its
    /// sublayers are placed in): always on iOS; on macOS when an odd number
    /// of layers from `layer` up are geometry-flipped (an AppKit flipped
    /// view's layer is).
    public static func isYDown(in layer: CALayer) -> Bool {
        #if os(iOS) || os(tvOS) || os(visionOS)
        return true
        #else
        var flips = 0
        var current: CALayer? = layer
        while let each = current {
            if each.isGeometryFlipped { flips += 1 }
            current = each.superlayer
        }
        return flips % 2 == 1
        #endif
    }

    /// `points` downward on screen, as a y offset in `layer`'s coordinates.
    public static func down(_ points: CGFloat, in layer: CALayer) -> CGFloat {
        isYDown(in: layer) ? points : -points
    }
}
