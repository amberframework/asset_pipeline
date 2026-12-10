// APSKTabOutline.swift — the silhouette of a `UI::Form` section's tab.
//
// A section with a `UI::TabShape` mounts its tab as a stack whose surface
// style draws the tab's fill and shadows (SurfaceStyle.swift). This cuts
// the stack's layer to the tab's outline with one shape-layer mask: the
// path is made when the layer's size changes and at no other time.
//
// Outline kinds, as `UI::TabShape#value` numbers them:
//   0 Angled  — square on the left, the right edge slanting down 16 points.
//   1 Rounded — 7-point rounded top corners, square bottom.
//   2 Notched — every corner cut off by 6 points.
//   3 Flush   — no mask.

import CoreGraphics
import Foundation
import ObjectiveC
import QuartzCore

public final class APSKTabOutline: NSObject {
    public enum Kind: Int32 {
        case angled = 0
        case rounded = 1
        case notched = 2
        case flush = 3
    }

    public let kind: Kind
    public let mask = CAShapeLayer()
    private weak var hostLayer: CALayer?
    private var observation: NSKeyValueObservation?
    private static var outlineKey: UInt8 = 0

    /// Installs the outline on `layer`, replacing one set before.
    @discardableResult
    public static func install(on layer: CALayer, kind: Kind) -> APSKTabOutline {
        let outline = APSKTabOutline(host: layer, kind: kind)
        objc_setAssociatedObject(layer, &outlineKey, outline, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return outline
    }

    /// The outline installed on `layer`, if any.
    public static func outline(on layer: CALayer) -> APSKTabOutline? {
        objc_getAssociatedObject(layer, &outlineKey) as? APSKTabOutline
    }

    private init(host: CALayer, kind: Kind) {
        self.kind = kind
        super.init()
        hostLayer = host
        APSKEffectLayers.disableImplicitAnimations(on: mask)
        mask.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull()]
        if kind == .flush {
            host.mask = nil
            return
        }
        host.mask = mask
        observation = host.observe(\.bounds, options: [.new]) { [weak self] _, _ in self?.layout() }
        layout()
    }

    deinit {
        observation?.invalidate()
    }

    /// The outline for a tab of `size`, in a layer whose +y points down when
    /// `yDown`.
    public static func path(kind: Kind, size: CGSize, yDown: Bool) -> CGPath {
        let rect = CGRect(origin: .zero, size: size)
        // Top and bottom as seen on screen.
        let top = yDown ? rect.minY : rect.maxY
        let bottom = yDown ? rect.maxY : rect.minY
        let down: CGFloat = yDown ? 1 : -1
        let path = CGMutablePath()
        switch kind {
        case .angled:
            let slant = min(16, rect.width / 2)
            path.move(to: CGPoint(x: rect.minX, y: top))
            path.addLine(to: CGPoint(x: rect.maxX - slant, y: top))
            path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
            path.addLine(to: CGPoint(x: rect.minX, y: bottom))
        case .rounded:
            let radius = min(7, rect.width / 2, rect.height / 2)
            path.move(to: CGPoint(x: rect.minX, y: bottom))
            path.addLine(to: CGPoint(x: rect.minX, y: top + down * radius))
            path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: top), control: CGPoint(x: rect.minX, y: top))
            path.addLine(to: CGPoint(x: rect.maxX - radius, y: top))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: top + down * radius), control: CGPoint(x: rect.maxX, y: top))
            path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
        case .notched:
            let notch = min(6, rect.width / 2, rect.height / 2)
            path.move(to: CGPoint(x: rect.minX + notch, y: top))
            path.addLine(to: CGPoint(x: rect.maxX - notch, y: top))
            path.addLine(to: CGPoint(x: rect.maxX, y: top + down * notch))
            path.addLine(to: CGPoint(x: rect.maxX, y: bottom - down * notch))
            path.addLine(to: CGPoint(x: rect.maxX - notch, y: bottom))
            path.addLine(to: CGPoint(x: rect.minX + notch, y: bottom))
            path.addLine(to: CGPoint(x: rect.minX, y: bottom - down * notch))
            path.addLine(to: CGPoint(x: rect.minX, y: top + down * notch))
        case .flush:
            path.addRect(rect)
        }
        path.closeSubpath()
        return path
    }

    private func layout() {
        guard let host = hostLayer else { return }
        let size = host.bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = CGRect(origin: .zero, size: size)
        mask.path = Self.path(kind: kind, size: size, yDown: APSKEffectGeometry.isYDown(in: host))
        CATransaction.commit()
    }
}

/// Cuts the layer at *layerPointer* to a tab outline of *kind* (see the file
/// comment). Main thread only.
@_cdecl("apsk_surface_set_tab_outline")
public func apskSurfaceSetTabOutline(_ layerPointer: UnsafeMutableRawPointer, _ kind: Int32) {
    dispatchPrecondition(condition: .onQueue(.main))
    guard let outlineKind = APSKTabOutline.Kind(rawValue: kind) else { return }
    APSKTabOutline.install(on: APSKEffectHost.layer(from: layerPointer), kind: outlineKind)
}

/// The tab outline kind on the layer, or -1 when it has none. Specs use it.
@_cdecl("apsk_surface_tab_outline_kind")
public func apskSurfaceTabOutlineKind(_ layerPointer: UnsafeMutableRawPointer) -> Int32 {
    APSKTabOutline.outline(on: APSKEffectHost.layer(from: layerPointer))?.kind.rawValue ?? -1
}
