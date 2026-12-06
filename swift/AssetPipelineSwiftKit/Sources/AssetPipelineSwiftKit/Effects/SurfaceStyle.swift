// SurfaceStyle.swift — a view's fill, gradient and shadows as plain layers.
//
// `UI::View#background_fill_color`, `#linear_gradient`,
// `#list_of_inner_shadows` and `#list_of_drop_shadows` draw here, with the
// pieces in `APSKSurfaceDrawing`. One container layer sits under the view's
// content and holds, back to front: the drop shadows (a shadow path each),
// the fill, the gradient, and the inner shadows (a rendered image each).
//
// A drop shadow falls outside the shape only, as a CSS box-shadow does: when
// the fill does not fully cover it (no fill, or a fill or gradient stop with
// alpha below 1), each drop shadow is masked to everything but the shape.
// Under an opaque fill the shadow is hidden anyway and takes no mask.
//
// Everything is sized from the host layer's frame and drawn once for that
// size; the layers are laid out again only when the host's size, corner
// radius or backing scale changes. A change in the view's content touches
// none of them, and nothing runs per frame.

import CoreGraphics
import Foundation
import ObjectiveC
import QuartzCore

public final class APSKSurfaceStyle: NSObject {
    /// One shadow: its color, its offset on screen in points (+y down) and
    /// its Core Animation shadow radius.
    public struct Shadow {
        public let color: CGColor
        public let offset: CGSize
        public let radius: CGFloat
    }

    public let surface = CALayer()
    public let fill = CALayer()
    public private(set) var gradient: CAGradientLayer?
    public private(set) var gradientAngleDegrees: Double = 0
    public private(set) var listOfDropShadows: [(layer: CALayer, shadow: Shadow)] = []
    public private(set) var listOfInnerShadows: [(layer: CALayer, shadow: Shadow)] = []
    /// Clips the inner shadows to the host's shape.
    public let innerClip = CALayer()

    public private(set) weak var hostLayer: CALayer?
    private var listOfObservations: [NSKeyValueObservation] = []
    private static var styleKey: UInt8 = 0

    /// The surface style on `layer`, made and installed when `creating`.
    public static func style(on layer: CALayer, creating: Bool) -> APSKSurfaceStyle? {
        if let existing = objc_getAssociatedObject(layer, &styleKey) as? APSKSurfaceStyle { return existing }
        guard creating else { return nil }
        let style = APSKSurfaceStyle(host: layer)
        objc_setAssociatedObject(layer, &styleKey, style, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return style
    }

    private init(host: CALayer) {
        super.init()
        hostLayer = host
        for layer in [surface, fill, innerClip] { Self.quiet(layer) }
        fill.isHidden = true
        innerClip.masksToBounds = true
        surface.addSublayer(fill)
        surface.addSublayer(innerClip)
        // Under the view's own content.
        host.insertSublayer(surface, at: 0)
        listOfObservations = [
            host.observe(\.bounds, options: [.new]) { [weak self] _, _ in self?.layout() },
            host.observe(\.cornerRadius, options: [.new]) { [weak self] _, _ in self?.layout() },
            host.observe(\.contentsScale, options: [.new]) { [weak self] _, _ in self?.layout() },
        ]
        layout()
    }

    deinit {
        listOfObservations.forEach { $0.invalidate() }
    }

    private static func quiet(_ layer: CALayer) {
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        layer.actions?["shadowPath"] = NSNull()
        layer.actions?["colors"] = NSNull()
        layer.actions?["cornerRadius"] = NSNull()
        layer.actions?["backgroundColor"] = NSNull()
    }

    public func setFill(_ color: CGColor) {
        fill.backgroundColor = color
        fill.isHidden = false
        layout()
    }

    public func setGradient(colors: [CGColor], locations: [Double], angleDegrees: Double) {
        gradient?.removeFromSuperlayer()
        let layer = APSKEffectLayers.gradientLayer(colors: colors, locations: locations)
        Self.quiet(layer)
        layer.masksToBounds = true
        surface.insertSublayer(layer, above: fill)
        gradient = layer
        gradientAngleDegrees = angleDegrees
        layout()
    }

    /// Adds a shadow outside the shape, under the ones added before it.
    public func addDropShadow(_ shadow: Shadow) {
        let layer = CALayer()
        Self.quiet(layer)
        layer.shadowColor = shadow.color
        layer.shadowOpacity = 1
        layer.shadowRadius = shadow.radius
        surface.insertSublayer(layer, at: 0)
        listOfDropShadows.append((layer, shadow))
        layout()
    }

    /// Adds a shadow inside the shape, under the ones added before it.
    public func addInnerShadow(_ shadow: Shadow) {
        let layer = CALayer()
        Self.quiet(layer)
        innerClip.insertSublayer(layer, at: 0)
        listOfInnerShadows.append((layer, shadow))
        layout()
    }

    /// Whether the fill or the gradient covers the whole shape with opaque
    /// color, so a drop shadow under the shape cannot show.
    public var coversShapeOpaquely: Bool {
        if let gradient, let colors = gradient.colors as? [CGColor], !colors.isEmpty, colors.allSatisfy({ $0.alpha >= 1 }) {
            return true
        }
        if !fill.isHidden, let color = fill.backgroundColor, color.alpha >= 1 { return true }
        return false
    }

    /// The mask that keeps a drop shadow outside the shape: a rectangle that
    /// reaches past the shadow, with the shape cut out (even-odd).
    static func cutoutMask(local: CGRect, radius: CGFloat, shadow: Shadow) -> CAShapeLayer {
        let mask = CAShapeLayer()
        let outset = 3 * shadow.radius + abs(shadow.offset.width) + abs(shadow.offset.height) + 2
        let path = CGMutablePath()
        path.addRect(local.insetBy(dx: -outset, dy: -outset))
        path.addPath(APSKSurfaceDrawing.shapePath(in: local, radius: radius))
        mask.frame = local
        mask.path = path
        mask.fillRule = .evenOdd
        return mask
    }

    /// How many layers the style draws with: the fill when set, the
    /// gradient, and one per shadow.
    public var drawnLayerCount: Int {
        (fill.isHidden ? 0 : 1) + (gradient == nil ? 0 : 1) + listOfDropShadows.count + listOfInnerShadows.count
    }

    private func layout() {
        guard let host = hostLayer else { return }
        let bounds = host.bounds
        let local = CGRect(origin: .zero, size: bounds.size)
        let radius = max(0, min(host.cornerRadius, min(local.width, local.height) / 2))
        let yDown = APSKEffectGeometry.isYDown(in: host)
        let scale = max(host.contentsScale, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = bounds
        fill.frame = local
        fill.cornerRadius = radius
        fill.cornerCurve = host.cornerCurve
        innerClip.frame = local
        innerClip.cornerRadius = radius
        innerClip.cornerCurve = host.cornerCurve
        if let gradient {
            gradient.frame = local
            gradient.cornerRadius = radius
            gradient.cornerCurve = host.cornerCurve
            let line = APSKSurfaceDrawing.gradientLine(angleDegrees: gradientAngleDegrees, yDown: yDown)
            gradient.startPoint = line.start
            gradient.endPoint = line.end
        }
        let cutsOut = !coversShapeOpaquely
        for (layer, shadow) in listOfDropShadows {
            layer.frame = local
            layer.shadowPath = APSKSurfaceDrawing.shapePath(in: local, radius: radius)
            layer.shadowOffset = CGSize(width: shadow.offset.width, height: yDown ? shadow.offset.height : -shadow.offset.height)
            layer.mask = cutsOut ? Self.cutoutMask(local: local, radius: radius, shadow: shadow) : nil
        }
        for (layer, shadow) in listOfInnerShadows {
            layer.frame = local
            layer.contentsScale = scale
            layer.contents = APSKSurfaceDrawing.innerShadowImage(size: local.size, radius: radius, scale: scale,
                                                                offset: shadow.offset, shadowRadius: shadow.radius,
                                                                color: shadow.color)
        }
        CATransaction.commit()
    }
}

// MARK: - Entry points

private func apskSurfaceColor(_ pointer: UnsafeMutableRawPointer) -> CGColor {
    Unmanaged<CGColor>.fromOpaque(pointer).takeUnretainedValue()
}

/// Fills the layer's surface with a color (a CGColor). Main thread only.
@_cdecl("apsk_surface_set_fill")
public func apskSurfaceSetFill(_ layerPointer: UnsafeMutableRawPointer, _ color: UnsafeMutableRawPointer) {
    APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: true)?.setFill(apskSurfaceColor(color))
}

/// Draws a gradient of `count` colors (CGColors) at `count` positions (0 to
/// 1) along a line at `angleDegrees`, counted as CSS does. Main thread only.
@_cdecl("apsk_surface_set_gradient")
public func apskSurfaceSetGradient(_ layerPointer: UnsafeMutableRawPointer,
                                   _ listOfColors: UnsafePointer<UnsafeMutableRawPointer?>,
                                   _ listOfPositions: UnsafePointer<Double>,
                                   _ count: Int32, _ angleDegrees: Double) {
    guard count >= 2 else { return }
    var colors: [CGColor] = []
    var locations: [Double] = []
    for index in 0..<Int(count) {
        guard let color = listOfColors[index] else { return }
        colors.append(apskSurfaceColor(color))
        locations.append(listOfPositions[index])
    }
    APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: true)?
        .setGradient(colors: colors, locations: locations, angleDegrees: angleDegrees)
}

/// Adds a shadow outside the layer's shape. Offsets are points on screen (+y
/// down); `blurRadius` is a CSS blur radius, twice Core Animation's shadow
/// radius. Main thread only.
@_cdecl("apsk_surface_add_drop_shadow")
public func apskSurfaceAddDropShadow(_ layerPointer: UnsafeMutableRawPointer, _ color: UnsafeMutableRawPointer,
                                     _ offsetX: Double, _ offsetY: Double, _ blurRadius: Double) {
    let shadow = APSKSurfaceStyle.Shadow(color: apskSurfaceColor(color), offset: CGSize(width: offsetX, height: offsetY),
                                         radius: CGFloat(max(0, blurRadius) / 2))
    APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: true)?.addDropShadow(shadow)
}

/// Adds a shadow inside the layer's shape, with the same units as a drop
/// shadow. Main thread only.
@_cdecl("apsk_surface_add_inner_shadow")
public func apskSurfaceAddInnerShadow(_ layerPointer: UnsafeMutableRawPointer, _ color: UnsafeMutableRawPointer,
                                      _ offsetX: Double, _ offsetY: Double, _ blurRadius: Double) {
    let shadow = APSKSurfaceStyle.Shadow(color: apskSurfaceColor(color), offset: CGSize(width: offsetX, height: offsetY),
                                         radius: CGFloat(max(0, blurRadius) / 2))
    APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: true)?.addInnerShadow(shadow)
}

/// How many layers the surface style on the layer draws with (fill,
/// gradient, one per shadow), or 0 when it has none. Specs use it.
@_cdecl("apsk_surface_drawn_layer_count")
public func apskSurfaceDrawnLayerCount(_ layerPointer: UnsafeMutableRawPointer) -> Int32 {
    Int32(APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: false)?.drawnLayerCount ?? 0)
}
