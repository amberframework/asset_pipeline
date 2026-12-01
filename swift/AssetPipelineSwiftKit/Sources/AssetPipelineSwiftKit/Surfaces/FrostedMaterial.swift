// FrostedMaterial — the frosted material behind a view (BUILD_PLAN C5,
// survey rows 08 and 61; Crystal `UI::Effects::FrostedMaterial`).
//
// Apple platforms draw their own fixed materials: Liquid Glass on macOS 26
// and iOS 26 (`NSGlassEffectView`, `UIGlassEffect`), the frosted
// `NSVisualEffectView` / `UIBlurEffect` before, or always when the author
// asks for `Frosted`. The window server composites them, so nothing runs on
// the main thread per frame. The material view sits behind the host's
// subviews, follows its size through autoresizing, and copies its corner
// radius with the app-wide corner curve.
//
// Lives outside `Effects/` because it needs AppKit and UIKit views.

import Foundation
import QuartzCore

#if canImport(UIKit)
import UIKit
public typealias APSKFrostedHostView = UIView
#elseif canImport(AppKit)
import AppKit
public typealias APSKFrostedHostView = NSView
#endif

/// A frosted material behind a view's content, fading in over the appear
/// duration (a short cross-fade under Reduce Motion).
public final class APSKFrostedMaterial: APSKEffect {
    /// The material thickness; raw values match Crystal's
    /// `UI::DesignTokens::ThicknessStep`.
    public enum Thickness: Int32 {
        case ultraThin = 0, thin, regular, thick, chrome
    }

    public static let appearAnimationKey = "apsk.frosted-material.appear"

    public let thickness: Thickness
    /// Use Liquid Glass where the OS has it (false: always frosted).
    public let prefersSystemGlass: Bool
    /// The `UI::DesignTokens::AppleSemantic` raw value for the macOS
    /// frosted material.
    public let appleRole: Int32
    public let hasEdge: Bool
    public let appearDuration: CFTimeInterval
    public let appearTiming: CAMediaTimingFunction
    public let reducedMotionDuration: CFTimeInterval

    /// The material view while attached.
    public private(set) var materialView: APSKFrostedHostView?

    public init(thickness: Thickness, prefersSystemGlass: Bool, appleRole: Int32, hasEdge: Bool,
                appearDuration: CFTimeInterval, appearTiming: CAMediaTimingFunction,
                reducedMotionDuration: CFTimeInterval) {
        self.thickness = thickness
        self.prefersSystemGlass = prefersSystemGlass
        self.appleRole = appleRole
        self.hasEdge = hasEdge
        self.appearDuration = appearDuration
        self.appearTiming = appearTiming
        self.reducedMotionDuration = reducedMotionDuration
    }

    /// Whether the attached material is Liquid Glass.
    public private(set) var isSystemGlass = false

    public func attach(to layer: CALayer) {
        guard let host = layer.delegate as? APSKFrostedHostView else { return }
        // The host's own curve: the renderer set it from the view's corner
        // shape (or the app-wide one) before the effect attached.
        let material = makeMaterialView(cornerRadius: layer.cornerRadius, cornerCurve: layer.cornerCurve)
        material.frame = host.bounds
        #if canImport(UIKit)
        material.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        material.isUserInteractionEnabled = false
        host.insertSubview(material, at: 0)
        #elseif canImport(AppKit)
        material.autoresizingMask = [.width, .height]
        host.addSubview(material, positioned: .below, relativeTo: nil)
        #endif
        materialView = material
        fadeIn(material)
    }

    public func detach() {
        materialView?.removeFromSuperview()
        materialView = nil
    }

    /// Nothing loops, so a Reduce Motion change leaves the material as it is.
    public func reduceMotionDidChange(on layer: CALayer) {}

    private func fadeIn(_ material: APSKFrostedHostView) {
        guard let materialLayer = apskBackingLayer(of: material) else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        if APSKEffectEnvironment.isReduceMotionOn {
            fade.duration = reducedMotionDuration
            fade.timingFunction = CAMediaTimingFunction(name: .linear)
        } else {
            fade.duration = appearDuration
            fade.timingFunction = appearTiming
        }
        materialLayer.add(fade, forKey: APSKFrostedMaterial.appearAnimationKey)
    }

    private func makeMaterialView(cornerRadius: CGFloat, cornerCurve: CALayerCornerCurve) -> APSKFrostedHostView {
        #if canImport(UIKit)
        let effect: UIVisualEffect
        if prefersSystemGlass, #available(iOS 26.0, *) {
            effect = UIGlassEffect()
            isSystemGlass = true
        } else {
            effect = UIBlurEffect(style: blurStyle)
        }
        let material = APSKFrostedMaterialEffectView(effect: effect, hasEdge: hasEdge && !isSystemGlass)
        material.layer.cornerRadius = cornerRadius
        material.layer.cornerCurve = cornerCurve
        material.clipsToBounds = cornerRadius > 0
        return material
        #elseif canImport(AppKit)
        if prefersSystemGlass, #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            isSystemGlass = true
            return glass
        }
        let material = APSKFrostedMaterialEffectView(hasEdge: hasEdge)
        material.material = visualEffectMaterial
        material.blendingMode = .withinWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = cornerRadius
        material.layer?.cornerCurve = cornerCurve
        material.layer?.masksToBounds = cornerRadius > 0
        return material
        #endif
    }

    #if canImport(UIKit)
    private var blurStyle: UIBlurEffect.Style {
        switch thickness {
        case .ultraThin: return .systemUltraThinMaterial
        case .thin: return .systemThinMaterial
        case .regular: return .systemMaterial
        case .thick: return .systemThickMaterial
        case .chrome: return .systemChromeMaterial
        }
    }
    #elseif canImport(AppKit)
    private var visualEffectMaterial: NSVisualEffectView.Material {
        switch appleRole {
        case 0: return .menu
        case 2: return .sidebar
        case 3: return .sheet
        case 4: return .headerView
        case 5: return .windowBackground
        case 6: return .hudWindow
        case 7: return .titlebar
        default: return .popover
        }
    }
    #endif
}

/// The material's faint edge, in the colors the web uses: a highlight that
/// is stronger on light surfaces. Resolved again when the appearance
/// changes.
enum APSKFrostedMaterialEdge {
    static let width: CGFloat = 1

    static func color(isDark: Bool) -> CGColor {
        CGColor(gray: 1, alpha: isDark ? 0.16 : 0.55)
    }
}

#if canImport(UIKit)
/// A `UIVisualEffectView` that keeps its edge color in step with the
/// appearance.
final class APSKFrostedMaterialEffectView: UIVisualEffectView {
    private let hasEdge: Bool

    init(effect: UIVisualEffect, hasEdge: Bool) {
        self.hasEdge = hasEdge
        super.init(effect: effect)
        updateEdge()
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: APSKFrostedMaterialEffectView, _: UITraitCollection) in
                view.updateEdge()
            }
        }
    }

    required init?(coder: NSCoder) {
        hasEdge = false
        super.init(coder: coder)
    }

    func updateEdge() {
        guard hasEdge else { return }
        layer.borderWidth = APSKFrostedMaterialEdge.width
        layer.borderColor = APSKFrostedMaterialEdge.color(isDark: traitCollection.userInterfaceStyle == .dark)
    }
}
#elseif canImport(AppKit)
/// An `NSVisualEffectView` that keeps its edge color in step with the
/// appearance.
final class APSKFrostedMaterialEffectView: NSVisualEffectView {
    private let hasEdge: Bool

    init(hasEdge: Bool) {
        self.hasEdge = hasEdge
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        hasEdge = false
        super.init(coder: coder)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateEdge()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateEdge()
    }

    func updateEdge() {
        guard hasEdge, let layer else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer.borderWidth = APSKFrostedMaterialEdge.width
        layer.borderColor = APSKFrostedMaterialEdge.color(isDark: isDark)
    }
}
#endif

/// Attaches the frosted material. `thickness` is a ThicknessStep raw value,
/// `nativeMaterial` 0 for the system default (Liquid Glass on 26) or 1 for
/// frosted, `appleRole` an AppleSemantic raw value. Main thread only.
@_cdecl("apsk_effect_frosted_material_attach")
public func apskEffectFrostedMaterialAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ thickness: Int32,
    _ nativeMaterial: Int32,
    _ appleRole: Int32,
    _ hasEdge: Int32,
    _ appearSeconds: Double,
    _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double,
    _ reducedSeconds: Double
) {
    let effect = APSKFrostedMaterial(
        thickness: APSKFrostedMaterial.Thickness(rawValue: thickness) ?? .regular,
        prefersSystemGlass: nativeMaterial == 0,
        appleRole: appleRole,
        hasEdge: hasEdge == 1,
        appearDuration: appearSeconds,
        appearTiming: CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2)),
        reducedMotionDuration: reducedSeconds
    )
    APSKEffectHost.attach(effect, named: "frosted-material", to: APSKEffectHost.layer(from: layerPointer))
}
