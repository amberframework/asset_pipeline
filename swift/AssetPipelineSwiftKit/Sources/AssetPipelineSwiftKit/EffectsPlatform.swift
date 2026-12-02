// EffectsPlatform — the platform half of the effect seam: the layer behind a
// rendered view, and the Reduce Motion setting with its change
// notification. Everything else in `Effects/` is Foundation and QuartzCore
// only.

import Foundation
import QuartzCore

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Platform reads for `APSKEffectEnvironment`. Main thread only.
enum APSKEffectPlatform {
    /// The platform's Reduce Motion setting.
    static func isReduceMotionOn() -> Bool {
        #if canImport(UIKit)
        return UIAccessibility.isReduceMotionEnabled
        #elseif canImport(AppKit)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        return false
        #endif
    }

    /// Calls `handler` on the main thread each time Reduce Motion changes.
    static func observeReduceMotionChanges(_ handler: @escaping () -> Void) {
        #if canImport(UIKit)
        _ = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in handler() }
        #elseif canImport(AppKit)
        _ = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in handler() }
        #endif
    }
}

/// The `CALayer` behind a rendered `NSView` or `UIView`, as an opaque
/// pointer (+0). On AppKit it turns on layer backing first, which changes how
/// a plain AppKit control (a text field, a scroll view) draws: only a view
/// that carries an effect is affected. NULL when the view has no layer.
@_cdecl("apsk_effect_host_layer")
public func apskEffectHostLayer(_ viewPointer: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    #if canImport(UIKit)
    let view = Unmanaged<UIView>.fromOpaque(viewPointer).takeUnretainedValue()
    return Unmanaged.passUnretained(view.layer).toOpaque()
    #elseif canImport(AppKit)
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    view.wantsLayer = true
    guard let layer = view.layer else { return nil }
    return Unmanaged.passUnretained(layer).toOpaque()
    #else
    return nil
    #endif
}

#if canImport(AppKit) && !canImport(UIKit)
/// Tells the effects on one view's layer when the pointer enters and leaves
/// the view (design guide, hover in and out). One per view that carries an
/// effect, made when its first effect attaches (`trackHover`), never per
/// frame. Its `NSTrackingArea` follows the view's visible rect, so layout
/// needs no update.
final class APSKEffectHoverTracker: NSResponder {
    /// The tracking area's `userInfo` key and value, which the tap-latency
    /// probe looks for to post its enter and exit events.
    static let userInfoKey = "apsk"
    static let userInfoValue = "effect-hover"
    private static var trackerKey: UInt8 = 0

    private weak var layer: CALayer?

    private init(layer: CALayer) {
        self.layer = layer
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Starts telling the effects on `layer` about the pointer over `view`.
    /// A second call for the same view does nothing.
    static func track(view: NSView, layer: CALayer) {
        guard objc_getAssociatedObject(view, &trackerKey) == nil else { return }
        let tracker = APSKEffectHoverTracker(layer: layer)
        // The view keeps its tracker (a tracking area does not retain its
        // owner).
        objc_setAssociatedObject(view, &trackerKey, tracker, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        view.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: tracker,
            userInfo: [userInfoKey: userInfoValue]
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        guard let layer else { return }
        APSKEffectHost.updateControlState(on: layer) { $0.isHovered = true }
    }

    override func mouseExited(with event: NSEvent) {
        guard let layer else { return }
        APSKEffectHost.updateControlState(on: layer) { $0.isHovered = false }
    }
}
#endif

extension APSKEffectPlatform {
    /// Starts sending hover to the effects on the layer behind `viewPointer`
    /// (macOS; touch screens have no hover).
    static func trackHover(viewPointer: UnsafeMutableRawPointer, layer: CALayer) {
        #if canImport(AppKit) && !canImport(UIKit)
        let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
        APSKEffectHoverTracker.track(view: view, layer: layer)
        #endif
    }
}

/// Platform colors effects read. Main thread only.
public enum APSKEffectPlatformColors {
    /// The person's accent color in the current appearance (AppKit's
    /// `controlAccentColor`, UIKit's `tintColor` default blue).
    /// C6c row 79: whether the app shows the dark appearance now (AppKit's
    /// effective appearance, UIKit's current trait collection).
    public static func isDarkAppearance() -> Bool {
        #if canImport(UIKit)
        return UITraitCollection.current.userInterfaceStyle == .dark
        #elseif canImport(AppKit)
        guard let app = NSApp else { return false }
        return app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        #else
        return false
        #endif
    }

    public static func accent() -> CGColor {
        #if canImport(UIKit)
        return UIColor.systemBlue.cgColor
        #elseif canImport(AppKit)
        var color = NSColor.controlAccentColor.cgColor
        NSApp?.effectiveAppearance.performAsCurrentDrawingAppearance {
            color = NSColor.controlAccentColor.cgColor
        }
        return color
        #else
        return CGColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 1)
        #endif
    }
}

/// Which way "down" points in a plain layer's space on this platform.
enum APSKEffectPlatformGeometry {
    /// UIKit layers run top-down; AppKit layers run bottom-up unless their
    /// view is flipped (then `CALayer.isGeometryFlipped` is set).
    #if canImport(UIKit)
    static let layersAreTopDown = true
    #else
    static let layersAreTopDown = false
    #endif
}
