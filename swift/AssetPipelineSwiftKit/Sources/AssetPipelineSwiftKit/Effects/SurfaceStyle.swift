// SurfaceStyle.swift — a view's fill, gradient and shadows as plain layers.
//
// `UI::View#background_fill_color`, `#linear_gradient`,
// `#list_of_inner_shadows` and `#list_of_drop_shadows` draw here, with the
// pieces in `APSKSurfaceDrawing`. One container layer sits under the view's
// content and holds, back to front: the drop shadows (a shadow path each),
// the fill, the gradient, and the inner shadows (the shadow of a ring around
// the shape each, clipped to the shape). No piece is a bitmap of ours, so a
// resize costs new paths only, and Core Animation renders the shadows.
//
// The container is a sublayer of the host, and a layer draws its own
// contents under its sublayers. So the host must be a view that holds other
// views and draws nothing itself: a stack, a plain view, or the backing view
// `apsk_surface_host_for_view` puts behind a control that draws its own
// content (a label, a SwiftUI hosted leaf).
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
#if os(macOS)
import AppKit
import SwiftUI
#endif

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
    public private(set) var listOfDropShadows: [(layer: CALayer, shadow: Shadow, mask: CAShapeLayer)] = []
    public private(set) var listOfInnerShadows: [(layer: CALayer, shadow: Shadow)] = []
    /// Clips the inner shadows to the host's shape.
    public let innerClip = CALayer()

    /// The shape the surface takes in place of the host's rounded rectangle
    /// (a form section's tab, `APSKTabOutline.swift`): for a local rect and
    /// whether +y points down, the outline path. nil keeps the rounded
    /// rectangle. The fill, gradient and inner shadows are masked to it and
    /// the drop shadows are cast from it.
    public var outline: ((CGRect, Bool) -> CGPath)? {
        didSet { layout() }
    }
    /// The masks that cut the fill, gradient and inner shadows to `outline`,
    /// made the first time an outline is set.
    private var outlineMasks: [CAShapeLayer] = []

    /// Which face of the surface a style draws: the resting face
    /// (`UI::View`'s own surface inputs), or the face a button shows while
    /// hovered or pressed (`UI::Button#hovered_surface_style`,
    /// `#pressed_surface_style`). Each face is its own container, drawn and
    /// laid out once; an interaction only hides one and shows another
    /// (`APSKSurfaceInteraction`). The raw values are shared with Crystal.
    public enum Face: Int32, CaseIterable {
        case resting = 0
        case hovered = 1
        case pressed = 2
    }

    public let face: Face
    public private(set) weak var hostLayer: CALayer?
    private var listOfObservations: [NSKeyValueObservation] = []
    private static var styleKey: UInt8 = 0
    private static var hoveredStyleKey: UInt8 = 0
    private static var pressedStyleKey: UInt8 = 0

    /// The resting surface style on `layer`, made and installed when `creating`.
    public static func style(on layer: CALayer, creating: Bool) -> APSKSurfaceStyle? {
        style(on: layer, face: .resting, creating: creating)
    }

    /// The style of one face on `layer`, made and installed when
    /// `creating`. A hovered or pressed face starts hidden.
    public static func style(on layer: CALayer, face: Face, creating: Bool) -> APSKSurfaceStyle? {
        if let existing = associatedStyle(on: layer, face: face) { return existing }
        guard creating else { return nil }
        let style = APSKSurfaceStyle(host: layer, face: face)
        switch face {
        case .resting: objc_setAssociatedObject(layer, &styleKey, style, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        case .hovered: objc_setAssociatedObject(layer, &hoveredStyleKey, style, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        case .pressed: objc_setAssociatedObject(layer, &pressedStyleKey, style, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        return style
    }

    private static func associatedStyle(on layer: CALayer, face: Face) -> APSKSurfaceStyle? {
        switch face {
        case .resting: return objc_getAssociatedObject(layer, &styleKey) as? APSKSurfaceStyle
        case .hovered: return objc_getAssociatedObject(layer, &hoveredStyleKey) as? APSKSurfaceStyle
        case .pressed: return objc_getAssociatedObject(layer, &pressedStyleKey) as? APSKSurfaceStyle
        }
    }

    private init(host: CALayer, face: Face) {
        self.face = face
        super.init()
        hostLayer = host
        for layer in [surface, fill, innerClip] { Self.quiet(layer) }
        surface.isHidden = face != .resting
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

    /// How many times the style was cleared for new values. Specs use it to
    /// show a patch left a face alone.
    public private(set) var clearCount = 0

    /// Takes every piece off, for a patch that sets new surface values on
    /// the mounted view. The container stays, so the view keeps its place.
    public func clear() {
        clearCount += 1
        fill.isHidden = true
        fill.backgroundColor = nil
        gradient?.removeFromSuperlayer()
        gradient = nil
        listOfDropShadows.forEach { $0.layer.removeFromSuperlayer() }
        listOfDropShadows = []
        listOfInnerShadows.forEach { $0.layer.removeFromSuperlayer() }
        listOfInnerShadows = []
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
        let mask = CAShapeLayer()
        Self.quiet(mask)
        mask.fillRule = .evenOdd
        surface.insertSublayer(layer, at: 0)
        listOfDropShadows.append((layer, shadow, mask))
        layout()
    }

    /// Adds a shadow inside the shape, under the ones added before it.
    public func addInnerShadow(_ shadow: Shadow) {
        let layer = CALayer()
        Self.quiet(layer)
        layer.shadowColor = shadow.color
        layer.shadowOpacity = 1
        layer.shadowRadius = shadow.radius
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

    /// The path of the mask that keeps a drop shadow outside the shape: a
    /// rectangle that reaches past the shadow, with the shape cut out
    /// (even-odd).
    static func cutoutPath(local: CGRect, radius: CGFloat, shadow: Shadow) -> CGPath {
        let outset = 3 * shadow.radius + abs(shadow.offset.width) + abs(shadow.offset.height) + 2
        let path = CGMutablePath()
        path.addRect(local.insetBy(dx: -outset, dy: -outset))
        path.addPath(APSKSurfaceDrawing.shapePath(in: local, radius: radius))
        return path
    }

    /// The cut-out mask path around an arbitrary *shape* (see the rounded
    /// rectangle form above).
    static func cutoutPath(local: CGRect, shape: CGPath, shadow: Shadow) -> CGPath {
        let outset = 3 * shadow.radius + abs(shadow.offset.width) + abs(shadow.offset.height) + 2
        let path = CGMutablePath()
        path.addRect(local.insetBy(dx: -outset, dy: -outset))
        path.addPath(shape)
        return path
    }

    /// Masks the fill, the gradient and the inner-shadow clip to *path*, or
    /// takes the masks off when there is no outline.
    private func applyOutlineMasks(_ path: CGPath?, local: CGRect) {
        let targets: [CALayer] = [fill, innerClip] + (gradient.map { [$0] } ?? [])
        guard let path else {
            for target in targets where target.mask != nil { target.mask = nil }
            return
        }
        while outlineMasks.count < targets.count {
            let mask = CAShapeLayer()
            Self.quiet(mask)
            mask.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull()]
            outlineMasks.append(mask)
        }
        for (index, target) in targets.enumerated() {
            let mask = outlineMasks[index]
            mask.frame = local
            mask.path = path
            if target.mask !== mask { target.mask = mask }
        }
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = bounds
        fill.frame = local
        fill.cornerRadius = radius
        fill.cornerCurve = host.cornerCurve
        innerClip.frame = local
        innerClip.cornerRadius = radius
        innerClip.cornerCurve = host.cornerCurve
        let outlinePath = outline?(local, yDown)
        applyOutlineMasks(outlinePath, local: local)
        if let gradient {
            gradient.frame = local
            gradient.cornerRadius = radius
            gradient.cornerCurve = host.cornerCurve
            let line = APSKSurfaceDrawing.gradientLine(angleDegrees: gradientAngleDegrees, yDown: yDown)
            gradient.startPoint = line.start
            gradient.endPoint = line.end
        }
        let cutsOut = !coversShapeOpaquely
        for (layer, shadow, mask) in listOfDropShadows {
            layer.frame = local
            layer.shadowPath = outlinePath ?? APSKSurfaceDrawing.shapePath(in: local, radius: radius)
            layer.shadowOffset = CGSize(width: shadow.offset.width, height: yDown ? shadow.offset.height : -shadow.offset.height)
            if cutsOut, let outlinePath {
                mask.frame = local
                mask.path = Self.cutoutPath(local: local, shape: outlinePath, shadow: shadow)
                if layer.mask !== mask { layer.mask = mask }
            } else if cutsOut {
                // One mask per shadow, kept: a relayout gives it a new path.
                mask.frame = local
                mask.path = Self.cutoutPath(local: local, radius: radius, shadow: shadow)
                if layer.mask !== mask { layer.mask = mask }
            } else {
                layer.mask = nil
            }
        }
        for (layer, shadow) in listOfInnerShadows {
            layer.frame = local
            let reach = max(20, 3 * shadow.radius + abs(shadow.offset.width) + abs(shadow.offset.height) + 2)
            layer.shadowPath = APSKSurfaceDrawing.innerShadowCaster(in: local, radius: radius, reach: reach)
            layer.shadowOffset = CGSize(width: shadow.offset.width, height: yDown ? shadow.offset.height : -shadow.offset.height)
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
    dispatchPrecondition(condition: .onQueue(.main))
    APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: true)?.setFill(apskSurfaceColor(color))
}

/// Draws a gradient of `count` colors (CGColors) at `count` positions (0 to
/// 1) along a line at `angleDegrees`, counted as CSS does. Main thread only.
@_cdecl("apsk_surface_set_gradient")
public func apskSurfaceSetGradient(_ layerPointer: UnsafeMutableRawPointer,
                                   _ listOfColors: UnsafePointer<UnsafeMutableRawPointer?>,
                                   _ listOfPositions: UnsafePointer<Double>,
                                   _ count: Int32, _ angleDegrees: Double) {
    dispatchPrecondition(condition: .onQueue(.main))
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
    dispatchPrecondition(condition: .onQueue(.main))
    let shadow = APSKSurfaceStyle.Shadow(color: apskSurfaceColor(color), offset: CGSize(width: offsetX, height: offsetY),
                                         radius: CGFloat(max(0, blurRadius) / 2))
    APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: true)?.addDropShadow(shadow)
}

/// Adds a shadow inside the layer's shape, with the same units as a drop
/// shadow. Main thread only.
@_cdecl("apsk_surface_add_inner_shadow")
public func apskSurfaceAddInnerShadow(_ layerPointer: UnsafeMutableRawPointer, _ color: UnsafeMutableRawPointer,
                                      _ offsetX: Double, _ offsetY: Double, _ blurRadius: Double) {
    dispatchPrecondition(condition: .onQueue(.main))
    let shadow = APSKSurfaceStyle.Shadow(color: apskSurfaceColor(color), offset: CGSize(width: offsetX, height: offsetY),
                                         radius: CGFloat(max(0, blurRadius) / 2))
    APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: true)?.addInnerShadow(shadow)
}

/// The style of the face (`APSKSurfaceStyle.Face` raw value) a face entry
/// point draws into, made when needed; nil for a value outside 0...2, which
/// draws nothing.
private func apskSurfaceFaceStyle(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32, creating: Bool) -> APSKSurfaceStyle? {
    guard let face = APSKSurfaceStyle.Face(rawValue: rawFace) else { return nil }
    return APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), face: face, creating: creating)
}

/// `apsk_surface_set_fill` for one face of the surface. Main thread only.
@_cdecl("apsk_surface_face_set_fill")
public func apskSurfaceFaceSetFill(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32, _ color: UnsafeMutableRawPointer) {
    dispatchPrecondition(condition: .onQueue(.main))
    apskSurfaceFaceStyle(layerPointer, rawFace, creating: true)?
        .setFill(apskSurfaceColor(color))
}

/// `apsk_surface_set_gradient` for one face of the surface. Main thread only.
@_cdecl("apsk_surface_face_set_gradient")
public func apskSurfaceFaceSetGradient(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32,
                                       _ listOfColors: UnsafePointer<UnsafeMutableRawPointer?>,
                                       _ listOfPositions: UnsafePointer<Double>,
                                       _ count: Int32, _ angleDegrees: Double) {
    dispatchPrecondition(condition: .onQueue(.main))
    guard count >= 2 else { return }
    var colors: [CGColor] = []
    var locations: [Double] = []
    for index in 0..<Int(count) {
        guard let color = listOfColors[index] else { return }
        colors.append(apskSurfaceColor(color))
        locations.append(listOfPositions[index])
    }
    apskSurfaceFaceStyle(layerPointer, rawFace, creating: true)?
        .setGradient(colors: colors, locations: locations, angleDegrees: angleDegrees)
}

/// `apsk_surface_add_drop_shadow` for one face of the surface. Main thread only.
@_cdecl("apsk_surface_face_add_drop_shadow")
public func apskSurfaceFaceAddDropShadow(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32, _ color: UnsafeMutableRawPointer,
                                         _ offsetX: Double, _ offsetY: Double, _ blurRadius: Double) {
    dispatchPrecondition(condition: .onQueue(.main))
    let shadow = APSKSurfaceStyle.Shadow(color: apskSurfaceColor(color), offset: CGSize(width: offsetX, height: offsetY),
                                         radius: CGFloat(max(0, blurRadius) / 2))
    apskSurfaceFaceStyle(layerPointer, rawFace, creating: true)?
        .addDropShadow(shadow)
}

/// `apsk_surface_add_inner_shadow` for one face of the surface. Main thread only.
@_cdecl("apsk_surface_face_add_inner_shadow")
public func apskSurfaceFaceAddInnerShadow(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32, _ color: UnsafeMutableRawPointer,
                                          _ offsetX: Double, _ offsetY: Double, _ blurRadius: Double) {
    dispatchPrecondition(condition: .onQueue(.main))
    let shadow = APSKSurfaceStyle.Shadow(color: apskSurfaceColor(color), offset: CGSize(width: offsetX, height: offsetY),
                                         radius: CGFloat(max(0, blurRadius) / 2))
    apskSurfaceFaceStyle(layerPointer, rawFace, creating: true)?
        .addInnerShadow(shadow)
}

/// How many layers one face of the surface draws with; 0 when it has none.
/// Specs use it.
@_cdecl("apsk_surface_face_drawn_layer_count")
public func apskSurfaceFaceDrawnLayerCount(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32) -> Int32 {
    Int32(apskSurfaceFaceStyle(layerPointer, rawFace, creating: false)?.drawnLayerCount ?? 0)
}

/// How many layers the surface style on the layer draws with (fill,
/// gradient, one per shadow), or 0 when it has none. Specs use it.
@_cdecl("apsk_surface_drawn_layer_count")
public func apskSurfaceDrawnLayerCount(_ layerPointer: UnsafeMutableRawPointer) -> Int32 {
    Int32(APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: false)?.drawnLayerCount ?? 0)
}

/// Takes every piece of the resting surface style on the layer off, for a
/// patch that sets new surface values. A button's hovered and pressed faces
/// stay (`apsk_surface_face_clear`). Main thread only.
@_cdecl("apsk_surface_clear")
public func apskSurfaceClear(_ layerPointer: UnsafeMutableRawPointer) {
    dispatchPrecondition(condition: .onQueue(.main))
    APSKSurfaceStyle.style(on: APSKEffectHost.layer(from: layerPointer), creating: false)?.clear()
}

/// How many times one face was cleared for new values (0 for a face never
/// drawn, or a value outside 0...2). Specs use it. Main thread only.
@_cdecl("apsk_surface_face_clear_count")
public func apskSurfaceFaceClearCount(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32) -> Int32 {
    dispatchPrecondition(condition: .onQueue(.main))
    return Int32(apskSurfaceFaceStyle(layerPointer, rawFace, creating: false)?.clearCount ?? 0)
}

/// Takes every piece of one face of the surface off, for a patch that
/// changed only that face; the other faces stay. A value outside 0...2
/// clears nothing. Main thread only.
@_cdecl("apsk_surface_face_clear")
public func apskSurfaceFaceClear(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32) {
    dispatchPrecondition(condition: .onQueue(.main))
    apskSurfaceFaceStyle(layerPointer, rawFace, creating: false)?.clear()
}

#if os(macOS)
/// The view a surface style is drawn behind a control on: a plain view that
/// holds the control, pinned to its four edges, and draws nothing itself.
/// The surface layers go under the control's own layer, so the control's
/// text and look draw on top of the fill and shadows.
public final class APSKSurfaceBackingView: NSView {
    public let content: NSView

    init(content: NSView) {
        self.content = content
        super.init(frame: content.frame)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

}

extension APSKSurfaceStyle {
    /// Whether a surface style can be drawn on the view itself: a container
    /// known to hold other views and draw nothing of its own (a stack, the
    /// overlay stack a `UI::ZStack` mounts as, a row line, a row list, a plain
    /// view, the AppKit button and toggle views, a backing view), so its content is all in sublayers above the
    /// surface. Any other view takes a backing view or no surface.
    static func drawsNothingItself(_ view: NSView) -> Bool {
        if view is APSKSurfaceBackingView || view is NSStackView || view is APSKOverlayStackView || view is APSKRowLineView
            || view is APSKAppKitButtonView || view is APSKAppKitToggleView {
            return true
        }
        if let rowList: AnyClass = NSClassFromString("APRowListView"), view.isKind(of: rowList) { return true }
        return type(of: view) == NSView.self
    }
}

/// The view to draw a surface style on for the control at *viewPointer*
/// (+1, consumed): the control itself when it draws nothing of its own,
/// else a backing view that holds it. Returns +1. Main thread only.
@_cdecl("apsk_surface_host_for_view")
public func apskSurfaceHostForView(_ viewPointer: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer {
    dispatchPrecondition(condition: .onQueue(.main))
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeRetainedValue()
    if APSKSurfaceStyle.drawsNothingItself(view) {
        return Unmanaged.passRetained(view).toOpaque()
    }
    return Unmanaged.passRetained(APSKSurfaceBackingView(content: view)).toOpaque()
}

/// The control a backing view holds (`apsk_surface_host_for_view`), or the
/// view itself when it is not a backing view. Not retained. The renderer sets
/// a control's accessibility properties on the control, so a patch reaches
/// them through here. Main thread only.
@_cdecl("apsk_surface_content_view")
public func apskSurfaceContentView(_ viewPointer: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer {
    dispatchPrecondition(condition: .onQueue(.main))
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    guard let backing = view as? APSKSurfaceBackingView else { return viewPointer }
    return Unmanaged.passUnretained(backing.content).toOpaque()
}

/// 1 when a surface style can be drawn on the view itself (a stack, an
/// overlay stack, a row line, a row list, a plain view, a backing view): the renderer draws a
/// surface on such a view at mount, and a patch sets new surface values on
/// it in place. Main thread only.
@_cdecl("apsk_surface_can_host")
public func apskSurfaceCanHost(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    dispatchPrecondition(condition: .onQueue(.main))
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    return APSKSurfaceStyle.drawsNothingItself(view) ? 1 : 0
}
#endif
