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
