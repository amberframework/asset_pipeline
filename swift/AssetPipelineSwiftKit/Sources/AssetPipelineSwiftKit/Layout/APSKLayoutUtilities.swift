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
// - The overlay stack also lays its children out (`APSKOverlayLayout`):
//   containers fill it, every other child keeps its natural size and is
//   placed by the ZStack's alignment (centered by default, survey row 67).
// - The async image loader runs `URLSession` off the main thread at the
//   view's priority and sets the image on the main queue.
//
// Nothing here runs per frame: each call does its work once, at render.

import Foundation
import ImageIO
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

/// How an overlay stack sizes its children. One rule on every platform:
/// a child the renderer marks to fill (`UI::View#fills_overlay?`: every
/// view with no natural size, such as stacks, maps and web views) or any
/// child of a `Fill` stack is stretched to the stack; every other child
/// (controls, images, sized shapes) keeps its natural size; then each is placed by
/// the stack's alignment. The stack's own explicit size always wins.
public enum APSKOverlayLayout {
    /// The fill constraints sit just below the renderer's explicit size pins
    /// (999), so a size the app sets on the stack or on the child wins, and
    /// well above content hugging (250 to 750), so a container really fills.
    public static let fillPriority: Float = 990

    private static var fillsKey: UInt8 = 0
    private static var placementKey: UInt8 = 0

    /// Marks *child* as filling the overlay stack it sits in, and places it
    /// again when it already sits in one.
    public static func setFills(_ fills: Bool, on child: APSKPlatformView) {
        objc_setAssociatedObject(
            child, &fillsKey,
            fills ? NSNumber(value: true) : nil,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        if let stack = child.superview as? APSKOverlayStackView {
            stack.place(child)
        }
    }

    /// Whether *child* was marked to fill its overlay stack.
    public static func fills(_ child: APSKPlatformView) -> Bool {
        (objc_getAssociatedObject(child, &fillsKey) as? NSNumber)?.boolValue ?? false
    }

    /// Replaces the constraints that place *child* in *stack*.
    static func place(_ child: APSKPlatformView, in stack: APSKPlatformView, alignment: APSKOverlayAlignment) {
        if let previous = objc_getAssociatedObject(child, &placementKey) as? [NSLayoutConstraint] {
            NSLayoutConstraint.deactivate(previous)
        }
        let placement = constraints(for: child, in: stack, alignment: alignment)
        NSLayoutConstraint.activate(placement)
        objc_setAssociatedObject(child, &placementKey, placement, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    static func constraints(for child: APSKPlatformView, in stack: APSKPlatformView, alignment: APSKOverlayAlignment) -> [NSLayoutConstraint] {
        child.translatesAutoresizingMaskIntoConstraints = false
        var list: [NSLayoutConstraint] = [
            child.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
            child.heightAnchor.constraint(lessThanOrEqualTo: stack.heightAnchor),
        ]
        if alignment == .fill || fills(child) {
            let fillWidth = child.widthAnchor.constraint(equalTo: stack.widthAnchor)
            let fillHeight = child.heightAnchor.constraint(equalTo: stack.heightAnchor)
            #if canImport(UIKit)
            fillWidth.priority = UILayoutPriority(fillPriority)
            fillHeight.priority = UILayoutPriority(fillPriority)
            #else
            fillWidth.priority = NSLayoutConstraint.Priority(fillPriority)
            fillHeight.priority = NSLayoutConstraint.Priority(fillPriority)
            #endif
            list += [fillWidth, fillHeight]
        }
        switch alignment {
        case .leading:
            list += [child.leadingAnchor.constraint(equalTo: stack.leadingAnchor), child.centerYAnchor.constraint(equalTo: stack.centerYAnchor)]
        case .trailing:
            list += [child.trailingAnchor.constraint(equalTo: stack.trailingAnchor), child.centerYAnchor.constraint(equalTo: stack.centerYAnchor)]
        case .top:
            list += [child.centerXAnchor.constraint(equalTo: stack.centerXAnchor), child.topAnchor.constraint(equalTo: stack.topAnchor)]
        case .bottom:
            list += [child.centerXAnchor.constraint(equalTo: stack.centerXAnchor), child.bottomAnchor.constraint(equalTo: stack.bottomAnchor)]
        case .center, .fill:
            list += [child.centerXAnchor.constraint(equalTo: stack.centerXAnchor), child.centerYAnchor.constraint(equalTo: stack.centerYAnchor)]
        }
        return list
    }
}

#if canImport(UIKit)
/// The `UIView` behind a `UI::ZStack` on iOS: places each child by
/// `APSKOverlayLayout`. A pass-through child already ignores touches
/// (`isUserInteractionEnabled`).
@objc(APSKOverlayStackView)
public final class APSKOverlayStackView: UIView {
    public var alignment: APSKOverlayAlignment = .center

    public override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        place(subview)
    }

    /// Places *child* again, after its fill mark changes.
    public func place(_ child: UIView) {
        APSKOverlayLayout.place(child, in: self, alignment: alignment)
    }
}
#else
/// The `NSView` behind a `UI::ZStack` on macOS. It places each child by
/// `APSKOverlayLayout`, and it finds the view under the pointer the way
/// `NSView` does, front child first, but skips a child marked with
/// `APSKLayout.setPassesHitsThrough`, so a decorative overlay leaves the
/// click to the control beneath it.
@objc(APSKOverlayStackView)
public final class APSKOverlayStackView: NSView {
    public var alignment: APSKOverlayAlignment = .center

    public override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        place(subview)
    }

    /// Places *child* again, after its fill mark changes.
    public func place(_ child: NSView) {
        APSKOverlayLayout.place(child, in: self, alignment: alignment)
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

#if canImport(UIKit)
/// The image type an image view shows on this platform.
typealias APSKPlatformImage = UIImage
#else
/// The image type an image view shows on this platform.
typealias APSKPlatformImage = NSImage
#endif

/// Loads a remote image into an image view at a `URLSessionTask` priority.
public enum APSKAsyncImageLoader {
    /// Starts loading *url* into *imageView* and returns the task, already
    /// resumed. Main thread only. The image is decoded on the session's queue
    /// and set on the main queue, so the first draw does no decoding there.
    /// Only the view's latest load sets its image: a load that a newer one
    /// replaced is canceled and its result dropped. A failed load (a transport
    /// error, an HTTP status outside 200 to 299, or a body that is not an
    /// image) empties the view, as a view mounted for that URL would be.
    @discardableResult
    public static func load(_ url: URL, into imageView: APSKPlatformView, priority: Float) -> URLSessionDataTask {
        let loadToken = startLoad(into: imageView)
        let task = URLSession.shared.dataTask(with: url) { [weak imageView] data, response, _ in
            var image: APSKPlatformImage?
            let succeeded = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? true
            if succeeded, let data { image = decodedImage(from: data) }
            let shown = image
            DispatchQueue.main.async {
                guard let imageView, isCurrentLoad(loadToken, of: imageView) else { return }
                setImage(shown, on: imageView)
            }
        }
        objc_setAssociatedObject(imageView, &currentTaskKey, task, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        task.priority = min(max(priority, 0), 1)
        task.resume()
        return task
    }

    /// The view's latest load (its task, to cancel, and a token that marks
    /// it), so a load the view no longer wants leaves it alone.
    private static var currentTaskKey: UInt8 = 0
    private static var currentLoadKey: UInt8 = 0

    static func isCurrentLoad(_ loadToken: NSObject, of imageView: APSKPlatformView) -> Bool {
        objc_getAssociatedObject(imageView, &currentLoadKey) as? NSObject === loadToken
    }

    /// Cancels the view's running load and marks a new one as its latest;
    /// returns the new load's token.
    static func startLoad(into imageView: APSKPlatformView) -> NSObject {
        (objc_getAssociatedObject(imageView, &currentTaskKey) as? URLSessionDataTask)?.cancel()
        objc_setAssociatedObject(imageView, &currentTaskKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        let loadToken = NSObject()
        objc_setAssociatedObject(imageView, &currentLoadKey, loadToken, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return loadToken
    }

    /// Empties the view for a URL that cannot load (one that does not parse),
    /// and drops any load still running for an earlier URL. Main thread only.
    public static func showNothing(in imageView: APSKPlatformView) {
        _ = startLoad(into: imageView)
        setImage(nil, on: imageView)
    }

    static func setImage(_ image: APSKPlatformImage?, on imageView: APSKPlatformView) {
        #if canImport(UIKit)
        (imageView as? UIImageView)?.image = image
        #else
        (imageView as? NSImageView)?.image = image
        #endif
    }

    #if canImport(UIKit)
    static func decodedImage(from data: Data) -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        return image.preparingForDisplay() ?? image
    }
    #else
    /// Decodes *data* now, on the calling queue, with its EXIF orientation
    /// applied and its point size taken from its DPI (72 when it has none),
    /// as `NSImage(data:)` would size it.
    static func decodedImage(from data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(pixelWidth, pixelHeight),
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let dotsPerInch = CGFloat((properties[kCGImagePropertyDPIWidth] as? Double) ?? 72)
        let scale = dotsPerInch > 0 ? 72 / dotsPerInch : 1
        return NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) * scale,
                                                      height: CGFloat(cgImage.height) * scale))
    }
    #endif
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

/// Marks a child view to fill the overlay stack it sits in
/// (`UI::View#fills_overlay?`).
@_cdecl("apsk_layout_set_fills_overlay")
public func apskLayoutSetFillsOverlay(_ viewPointer: UnsafeMutableRawPointer, _ fills: Int32) {
    APSKOverlayLayout.setFills(fills != 0, on: platformView(viewPointer))
}

/// Starts loading *url* into the image view at *priority* (0 to 1). An
/// unparsable URL empties the view.
@_cdecl("apsk_layout_load_async_image")
public func apskLayoutLoadAsyncImage(
    _ viewPointer: UnsafeMutableRawPointer, _ url: UnsafePointer<CChar>, _ priority: Float
) {
    guard let parsed = URL(string: String(cString: url)) else {
        APSKAsyncImageLoader.showNothing(in: platformView(viewPointer))
        return
    }
    APSKAsyncImageLoader.load(parsed, into: platformView(viewPointer), priority: priority)
}
