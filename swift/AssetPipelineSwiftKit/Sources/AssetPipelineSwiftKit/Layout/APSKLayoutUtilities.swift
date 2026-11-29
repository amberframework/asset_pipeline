// Layout utilities (BUILD_PLAN wave C2): the native side of
// `UI::View#aspect_ratio`, `UI::View#hit_testing` and
// `UI::AsyncImage#load_priority`.
//
// - An aspect ratio is one Auto Layout constraint, width equal to height times
//   the ratio, at priority 999, so a required size the app sets still wins.
// - Pass-through hit testing: UIKit has `isUserInteractionEnabled`. AppKit
//   has no per-view switch, so the view is marked, and a `UI::ZStack` (the
//   only container whose children overlap) is an `APSKOverlayStackView`,
//   which skips marked children when it finds the view under the pointer.
// - The overlay stack also lays its children out by the ZStack's alignment
//   (centered by default, survey row 67), on macOS and iOS.
// - The async image loader runs `URLSession` off the main thread at the
//   view's priority and sets the image on the main queue.
//
// Nothing here runs per frame: each call does its work once, at render.

import Foundation
import ObjectiveC
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The layout utilities a Crystal view carries, applied to its native view.
public enum APSKLayout {
    /// The identifier of the aspect-ratio constraint, so a second call
    /// replaces the first instead of adding a conflicting one.
    public static let aspectRatioConstraintIdentifier = "apsk.layout.aspect-ratio"

    private static var passesHitsThroughKey: UInt8 = 0

    /// Keeps *view* at *ratio* (width divided by height).
    @discardableResult
    public static func setAspectRatio(_ ratio: CGFloat, on view: APSKPlatformView) -> NSLayoutConstraint {
        for existing in view.constraints where existing.identifier == aspectRatioConstraintIdentifier {
            existing.isActive = false
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        let constraint = view.widthAnchor.constraint(equalTo: view.heightAnchor, multiplier: ratio)
        constraint.identifier = aspectRatioConstraintIdentifier
        #if canImport(UIKit)
        constraint.priority = UILayoutPriority(999)
        #else
        constraint.priority = NSLayoutConstraint.Priority(999)
        #endif
        constraint.isActive = true
        return constraint
    }

    /// The ratio constraint `setAspectRatio` placed on *view*, if any.
    public static func aspectRatioConstraint(of view: APSKPlatformView) -> NSLayoutConstraint? {
        view.constraints.first { $0.identifier == aspectRatioConstraintIdentifier }
    }

    /// Lets taps and clicks pass through *view* and everything in it.
    public static func setPassesHitsThrough(_ passes: Bool, on view: APSKPlatformView) {
        #if canImport(UIKit)
        view.isUserInteractionEnabled = !passes
        #endif
        objc_setAssociatedObject(
            view, &passesHitsThroughKey,
            passes ? NSNumber(value: true) : nil,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    /// Whether *view* was marked to pass taps and clicks through.
    public static func passesHitsThrough(_ view: APSKPlatformView) -> Bool {
        (objc_getAssociatedObject(view, &passesHitsThroughKey) as? NSNumber)?.boolValue ?? false
    }
}

/// Where an overlay stack places each child, after `UI::Alignment`
/// (the raw values match the Crystal enum's).
public enum APSKOverlayAlignment: Int32 {
    case leading = 0, center, trailing, top, bottom, fill
}

/// The constraints that place *child* inside *stack* by *alignment*, as
/// SwiftUI's ZStack does: a child keeps its natural size and is aligned,
/// a child with no natural size (a shape, an empty stack) fills the stack,
/// and the stack grows to its largest child. Called once per child, when it
/// is added; Auto Layout does the rest.
func apskOverlayConstraints(for child: APSKPlatformView, in stack: APSKPlatformView, alignment: APSKOverlayAlignment) -> [NSLayoutConstraint] {
    child.translatesAutoresizingMaskIntoConstraints = false
    if alignment == .fill {
        return [
            child.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            child.topAnchor.constraint(equalTo: stack.topAnchor),
            child.bottomAnchor.constraint(equalTo: stack.bottomAnchor),
        ]
    }
    var list: [NSLayoutConstraint] = [
        child.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
        child.heightAnchor.constraint(lessThanOrEqualTo: stack.heightAnchor),
    ]
    // Greedy children fill: below the default content hugging (250), so a
    // child with a natural size keeps it.
    let fillWidth = child.widthAnchor.constraint(equalTo: stack.widthAnchor)
    let fillHeight = child.heightAnchor.constraint(equalTo: stack.heightAnchor)
    #if canImport(UIKit)
    fillWidth.priority = UILayoutPriority(200)
    fillHeight.priority = UILayoutPriority(200)
    #else
    fillWidth.priority = NSLayoutConstraint.Priority(200)
    fillHeight.priority = NSLayoutConstraint.Priority(200)
    #endif
    list += [fillWidth, fillHeight]
    switch alignment {
    case .leading:
        list += [child.leadingAnchor.constraint(equalTo: stack.leadingAnchor), child.centerYAnchor.constraint(equalTo: stack.centerYAnchor)]
    case .trailing:
        list += [child.trailingAnchor.constraint(equalTo: stack.trailingAnchor), child.centerYAnchor.constraint(equalTo: stack.centerYAnchor)]
    case .top:
        list += [child.centerXAnchor.constraint(equalTo: stack.centerXAnchor), child.topAnchor.constraint(equalTo: stack.topAnchor)]
    case .bottom:
        list += [child.centerXAnchor.constraint(equalTo: stack.centerXAnchor), child.bottomAnchor.constraint(equalTo: stack.bottomAnchor)]
    default:
        list += [child.centerXAnchor.constraint(equalTo: stack.centerXAnchor), child.centerYAnchor.constraint(equalTo: stack.centerYAnchor)]
    }
    return list
}

#if canImport(UIKit)
/// The `UIView` behind a `UI::ZStack` on iOS: places each child by the
/// stack's alignment (`apskOverlayConstraints`). A pass-through child
/// already ignores touches (`isUserInteractionEnabled`).
@objc(APSKOverlayStackView)
public final class APSKOverlayStackView: UIView {
    public var alignment: APSKOverlayAlignment = .center

    public override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        NSLayoutConstraint.activate(apskOverlayConstraints(for: subview, in: self, alignment: alignment))
    }
}
#else
/// The `NSView` behind a `UI::ZStack` on macOS. It places each child by the
/// stack's alignment (`apskOverlayConstraints`), and it finds the view under
/// the pointer the way `NSView` does, front child first, but skips a child
/// marked with `APSKLayout.setPassesHitsThrough`, so a decorative overlay
/// leaves the click to the control beneath it.
@objc(APSKOverlayStackView)
public final class APSKOverlayStackView: NSView {
    public var alignment: APSKOverlayAlignment = .center

    public override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        NSLayoutConstraint.activate(apskOverlayConstraints(for: subview, in: self, alignment: alignment))
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard subviews.contains(where: APSKLayout.passesHitsThrough) else {
            return super.hitTest(point)
        }
        guard !isHidden else { return nil }
        // `point` is in the superview's coordinates, as `NSView.hitTest` takes it.
        let local = superview.map { convert(point, from: $0) } ?? point
        guard bounds.contains(local) else { return nil }
        for child in subviews.reversed() where !child.isHidden && !APSKLayout.passesHitsThrough(child) {
            if let hit = child.hitTest(local) { return hit }
        }
        return self
    }
}
#endif

/// Loads a remote image into an image view at a `URLSessionTask` priority.
public enum APSKAsyncImageLoader {
    /// Starts loading *url* into *imageView* and returns the task, already
    /// resumed. The image is set on the main queue; a failed load leaves the
    /// view as it was.
    @discardableResult
    public static func load(_ url: URL, into imageView: APSKPlatformView, priority: Float) -> URLSessionDataTask {
        let task = URLSession.shared.dataTask(with: url) { [weak imageView] data, _, _ in
            guard let data else { return }
            DispatchQueue.main.async {
                guard let imageView else { return }
                #if canImport(UIKit)
                (imageView as? UIImageView)?.image = UIImage(data: data)
                #else
                (imageView as? NSImageView)?.image = NSImage(data: data)
                #endif
            }
        }
        task.priority = min(max(priority, 0), 1)
        task.resume()
        return task
    }
}

// MARK: - @_cdecl entry points (src/ui/layout/native_host.cr)

private func platformView(_ pointer: UnsafeMutableRawPointer) -> APSKPlatformView {
    Unmanaged<APSKPlatformView>.fromOpaque(pointer).takeUnretainedValue()
}

@_cdecl("apsk_layout_set_aspect_ratio")
public func apskLayoutSetAspectRatio(_ viewPointer: UnsafeMutableRawPointer, _ ratio: Double) {
    APSKLayout.setAspectRatio(CGFloat(ratio), on: platformView(viewPointer))
}

/// The multiplier of the view's aspect-ratio constraint, or 0 when it has none.
@_cdecl("apsk_layout_aspect_ratio")
public func apskLayoutAspectRatio(_ viewPointer: UnsafeMutableRawPointer) -> Double {
    Double(APSKLayout.aspectRatioConstraint(of: platformView(viewPointer))?.multiplier ?? 0)
}

@_cdecl("apsk_layout_set_passes_hits_through")
public func apskLayoutSetPassesHitsThrough(_ viewPointer: UnsafeMutableRawPointer, _ passes: Int32) {
    APSKLayout.setPassesHitsThrough(passes != 0, on: platformView(viewPointer))
}

@_cdecl("apsk_layout_passes_hits_through")
public func apskLayoutPassesHitsThrough(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    APSKLayout.passesHitsThrough(platformView(viewPointer)) ? 1 : 0
}

/// A new `APSKOverlayStackView` for a `UI::ZStack`, +1 retained for the
/// Crystal handle. *alignment* is the `UI::Alignment` raw value.
@_cdecl("apsk_layout_make_overlay_stack")
public func apskLayoutMakeOverlayStack(_ alignment: Int32) -> UnsafeMutableRawPointer {
    let view = APSKOverlayStackView()
    view.alignment = APSKOverlayAlignment(rawValue: alignment) ?? .center
    return Unmanaged.passRetained(view).toOpaque()
}

/// Starts loading *url* into the image view at *priority* (0 to 1). An
/// unparsable URL loads nothing.
@_cdecl("apsk_layout_load_async_image")
public func apskLayoutLoadAsyncImage(
    _ viewPointer: UnsafeMutableRawPointer, _ url: UnsafePointer<CChar>, _ priority: Float
) {
    guard let parsed = URL(string: String(cString: url)) else { return }
    APSKAsyncImageLoader.load(parsed, into: platformView(viewPointer), priority: priority)
}
