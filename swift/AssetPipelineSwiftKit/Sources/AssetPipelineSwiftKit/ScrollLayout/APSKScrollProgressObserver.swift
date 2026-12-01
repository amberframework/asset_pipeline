// APSKScrollProgressObserver — the scroll progress hook of wave C7: one
// observer per scroll view that calls a closure with the scroll offset each
// time it moves. The collapsing header (row 25) is its first user; premium
// wave P4 reuses it for its scroll-linked effects.
//
// macOS: one `NSView.boundsDidChangeNotification` observer on the clip view.
// iOS: `scrollViewDidScroll` through the scroll view's delegate hub
// (`APSKScrollDelegateHub`, which also carries the snap rule).
//
// The closure runs on the main thread on every frame the offset moves, so
// whatever it does is main-thread work per frame: keep it to a few
// property writes inside `APSKScrollProgressObserver.withoutImplicitAnimation`.

import Foundation
import QuartzCore

#if canImport(UIKit)
import UIKit
public typealias APSKPlatformScrollView = UIScrollView
#elseif canImport(AppKit)
import AppKit
public typealias APSKPlatformScrollView = NSScrollView
#endif

/// Calls `onScroll` with the scroll view's offset from its content's leading
/// edge (top, or leading for a sideways-only scroller), past any content
/// inset, each time the offset changes. Holds one observer, removed when the
/// observer is released; the scroll view keeps its observers alive
/// (`APSKScrollProgressObserver.attach`).
public final class APSKScrollProgressObserver: NSObject {
    public typealias Handler = (_ offset: Double) -> Void

    private weak var scrollView: APSKPlatformScrollView?
    private let onScroll: Handler
    private let isHorizontal: Bool
    #if canImport(AppKit) && !canImport(UIKit)
    private var token: NSObjectProtocol?
    #endif

    private init(scrollView: APSKPlatformScrollView, isHorizontal: Bool, onScroll: @escaping Handler) {
        self.scrollView = scrollView
        self.isHorizontal = isHorizontal
        self.onScroll = onScroll
        super.init()
    }

    /// Creates the observer, keeps it alive for as long as *scrollView*, and
    /// reports the current offset once.
    @discardableResult
    public static func attach(to scrollView: APSKPlatformScrollView, isHorizontal: Bool = false,
                              onScroll: @escaping Handler) -> APSKScrollProgressObserver {
        let observer = APSKScrollProgressObserver(scrollView: scrollView, isHorizontal: isHorizontal, onScroll: onScroll)
        #if canImport(UIKit)
        APSKScrollDelegateHub.hub(for: scrollView).progressObservers.append(observer)
        #elseif canImport(AppKit)
        let clipView = scrollView.contentView
        clipView.postsBoundsChangedNotifications = true
        observer.token = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clipView, queue: nil
        ) { [weak observer] _ in observer?.scrollDidMove() }
        APSKScrollGeometry.retain(observer, on: scrollView)
        #endif
        observer.scrollDidMove()
        return observer
    }

    #if canImport(AppKit) && !canImport(UIKit)
    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }
    #endif

    /// Reads the offset and calls the handler.
    func scrollDidMove() {
        guard let scrollView else { return }
        onScroll(APSKScrollGeometry.offset(of: scrollView, isHorizontal: isHorizontal))
    }

    /// Runs *body* with Core Animation's implicit animations off, so the
    /// per-frame writes land in this frame.
    public static func withoutImplicitAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }
}

/// The scroll-axis geometry both helpers read: offsets from the content's
/// leading edge past the content inset, viewport length inside the insets,
/// and the frames of the content stack's children.
enum APSKScrollGeometry {
    #if canImport(UIKit)
    /// True when a sideways scroller runs right to left: offsets, child
    /// edges and the leading padding are measured from the right edge.
    static func isRightToLeft(_ scrollView: UIScrollView, isHorizontal: Bool) -> Bool {
        isHorizontal && scrollView.effectiveUserInterfaceLayoutDirection == .rightToLeft
    }

    static func offset(of scrollView: UIScrollView, isHorizontal: Bool) -> Double {
        let inset = scrollView.adjustedContentInset
        if !isHorizontal { return Double(scrollView.contentOffset.y + inset.top) }
        let fromLeft = Double(scrollView.contentOffset.x + inset.left)
        if !isRightToLeft(scrollView, isHorizontal: true) { return fromLeft }
        return contentLength(of: scrollView, isHorizontal: true) - viewportLength(of: scrollView, isHorizontal: true) - fromLeft
    }

    static func viewportLength(of scrollView: UIScrollView, isHorizontal: Bool) -> Double {
        let inset = scrollView.adjustedContentInset
        return Double(isHorizontal ? scrollView.bounds.width - inset.left - inset.right
                                   : scrollView.bounds.height - inset.top - inset.bottom)
    }

    static func contentOffset(for offset: Double, in scrollView: UIScrollView, isHorizontal: Bool) -> CGPoint {
        let inset = scrollView.adjustedContentInset
        if !isHorizontal { return CGPoint(x: scrollView.contentOffset.x, y: CGFloat(offset) - inset.top) }
        let fromLeft = isRightToLeft(scrollView, isHorizontal: true)
            ? contentLength(of: scrollView, isHorizontal: true) - viewportLength(of: scrollView, isHorizontal: true) - offset
            : offset
        return CGPoint(x: CGFloat(fromLeft) - inset.left, y: scrollView.contentOffset.y)
    }

    static func contentStack(of scrollView: UIScrollView) -> UIView? {
        scrollView.subviews.first { $0 is UIStackView } ?? scrollView.subviews.first
    }

    static func contentLength(of scrollView: UIScrollView, isHorizontal: Bool) -> Double {
        Double(isHorizontal ? scrollView.contentSize.width : scrollView.contentSize.height)
    }

    static func childEdges(of scrollView: UIScrollView, isHorizontal: Bool) -> [(leading: Double, length: Double)] {
        guard let stack = contentStack(of: scrollView) else { return [] }
        let children = (stack as? UIStackView)?.arrangedSubviews ?? stack.subviews
        return children.map { child in
            let frame = child.convert(child.bounds, to: stack)
            if !isHorizontal { return (Double(frame.minY), Double(frame.height)) }
            if isRightToLeft(scrollView, isHorizontal: true) {
                return (Double(stack.bounds.width - frame.maxX), Double(frame.width))
            }
            return (Double(frame.minX), Double(frame.width))
        }
    }
    #elseif canImport(AppKit)
    private static var retainedKey: UInt8 = 0

    /// Keeps *object* alive for as long as *view* (several per view).
    static func retain(_ object: AnyObject, on view: NSView) {
        let list: NSMutableArray
        if let existing = objc_getAssociatedObject(view, &retainedKey) as? NSMutableArray {
            list = existing
        } else {
            list = NSMutableArray()
            objc_setAssociatedObject(view, &retainedKey, list, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        list.add(object)
    }

    private static func leadingInset(of scrollView: NSScrollView, isHorizontal: Bool) -> Double {
        let insets = scrollView.contentView.contentInsets
        return Double(isHorizontal ? insets.left : insets.top)
    }

    /// The offset from the content's leading edge. A flipped document (an
    /// NSStackView, the renderer's content) grows down from y = 0; an
    /// unflipped one measures from its top edge.
    /// True when a sideways scroller runs right to left: offsets, child
    /// edges and the leading padding are measured from the right edge.
    static func isRightToLeft(_ scrollView: NSScrollView, isHorizontal: Bool) -> Bool {
        isHorizontal && scrollView.userInterfaceLayoutDirection == .rightToLeft
    }

    static func offset(of scrollView: NSScrollView, isHorizontal: Bool) -> Double {
        let clip = scrollView.contentView
        let origin = clip.bounds.origin
        if isHorizontal {
            let fromLeft = Double(origin.x) + Double(clip.contentInsets.left)
            if !isRightToLeft(scrollView, isHorizontal: true) { return fromLeft }
            return contentLength(of: scrollView, isHorizontal: true) - viewportLength(of: scrollView, isHorizontal: true) - fromLeft
        }
        // The renderer pins the document's top to the clip view's top, so the
        // document's frame is not at y = 0: measure from its top edge. An
        // NSStackView is unflipped, so its top is its frame's maxY.
        let insetTop = leadingInset(of: scrollView, isHorizontal: false)
        guard let document = scrollView.documentView else { return Double(origin.y) + insetTop }
        if clip.isFlipped { return Double(origin.y - document.frame.minY) + insetTop }
        return Double(document.frame.maxY - origin.y - clip.bounds.height) + insetTop
    }

    static func viewportLength(of scrollView: NSScrollView, isHorizontal: Bool) -> Double {
        let clip = scrollView.contentView
        let insets = clip.contentInsets
        return Double(isHorizontal ? clip.bounds.width - insets.left - insets.right
                                   : clip.bounds.height - insets.top - insets.bottom)
    }

    static func boundsOrigin(for offset: Double, in scrollView: NSScrollView, isHorizontal: Bool) -> NSPoint {
        let clip = scrollView.contentView
        var origin = clip.bounds.origin
        if isHorizontal {
            let fromLeft = isRightToLeft(scrollView, isHorizontal: true)
                ? contentLength(of: scrollView, isHorizontal: true) - viewportLength(of: scrollView, isHorizontal: true) - offset
                : offset
            origin.x = CGFloat(fromLeft) - clip.contentInsets.left
        } else {
            let insetTop = leadingInset(of: scrollView, isHorizontal: false)
            let document = scrollView.documentView
            if clip.isFlipped {
                origin.y = (document?.frame.minY ?? 0) + CGFloat(offset - insetTop)
            } else {
                origin.y = (document?.frame.maxY ?? clip.bounds.height) - clip.bounds.height - CGFloat(offset - insetTop)
            }
        }
        return origin
    }

    static func contentLength(of scrollView: NSScrollView, isHorizontal: Bool) -> Double {
        guard let document = scrollView.documentView else { return 0 }
        return Double(isHorizontal ? document.frame.width : document.frame.height)
    }

    /// Each child of the content stack (placeholder rows of a visible-rows
    /// list included) as its leading edge and length along the axis.
    static func childEdges(of scrollView: NSScrollView, isHorizontal: Bool) -> [(leading: Double, length: Double)] {
        guard let document = scrollView.documentView else { return [] }
        let children = (document as? NSStackView)?.arrangedSubviews ?? document.subviews
        let documentHeight = Double(document.bounds.height)
        return children.map { child in
            let frame = child.convert(child.bounds, to: document)
            if isHorizontal {
                if isRightToLeft(scrollView, isHorizontal: true) {
                    return (Double(document.bounds.width - frame.maxX), Double(frame.width))
                }
                return (Double(frame.minX), Double(frame.width))
            }
            let top = document.isFlipped ? Double(frame.minY) : documentHeight - Double(frame.maxY)
            return (top, Double(frame.height))
        }
    }

    /// Moves the scroll view to *offset* at once.
    static func scroll(_ scrollView: NSScrollView, to offset: Double, isHorizontal: Bool) {
        let clip = scrollView.contentView
        clip.scroll(to: boundsOrigin(for: offset, in: scrollView, isHorizontal: isHorizontal))
        scrollView.reflectScrolledClipView(clip)
    }

    /// Moves the scroll view to *offset* over *duration* seconds, as a
    /// person's scroll does: AppKit animates the clip view's bounds origin,
    /// one bounds change (and one progress observer call) per frame.
    static func animateScroll(_ scrollView: NSScrollView, to offset: Double, isHorizontal: Bool, duration: TimeInterval) {
        let clip = scrollView.contentView
        let origin = boundsOrigin(for: offset, in: scrollView, isHorizontal: isHorizontal)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(origin)
        } completionHandler: { [weak scrollView] in
            guard let scrollView else { return }
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    /// The first NSScrollView at or inside *view* (a collapsing header's
    /// container holds its scroll view), or nil.
    static func scrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView { return scrollView }
        for subview in view.subviews {
            if let found = scrollView(in: subview) { return found }
        }
        return nil
    }
    #endif
}

#if canImport(UIKit)
/// The one delegate a UIKit scroll view gets from asset_pipeline: it drives
/// the progress observers from `scrollViewDidScroll` and sets the snap
/// target in `scrollViewWillEndDragging`. The scroll view keeps it alive.
///
/// A delegate the scroll view already had stays in the chain: the hub calls
/// it first in the two methods it handles (the snap then adjusts the target
/// that delegate chose) and forwards every other delegate message to it.
final class APSKScrollDelegateHub: NSObject, UIScrollViewDelegate {
    private static var key: UInt8 = 0
    var progressObservers: [APSKScrollProgressObserver] = []
    var snapHelper: APSKScrollSnapHelper?
    /// The delegate the scroll view had before the hub (not retained, as
    /// UIScrollView does not retain its delegate).
    private(set) weak var chainedDelegate: UIScrollViewDelegate?

    static func hub(for scrollView: UIScrollView) -> APSKScrollDelegateHub {
        if let hub = objc_getAssociatedObject(scrollView, &key) as? APSKScrollDelegateHub { return hub }
        let hub = APSKScrollDelegateHub()
        hub.chainedDelegate = scrollView.delegate
        objc_setAssociatedObject(scrollView, &key, hub, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        scrollView.delegate = hub
        return hub
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || (chainedDelegate?.responds(to: selector) ?? false)
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        if let chainedDelegate, chainedDelegate.responds(to: selector) { return chainedDelegate }
        return super.forwardingTarget(for: selector)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        chainedDelegate?.scrollViewDidScroll?(scrollView)
        for observer in progressObservers { observer.scrollDidMove() }
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        chainedDelegate?.scrollViewWillEndDragging?(scrollView, withVelocity: velocity,
                                                    targetContentOffset: targetContentOffset)
        guard let snapHelper else { return }
        targetContentOffset.pointee = snapHelper.targetContentOffset(for: targetContentOffset.pointee)
    }
}
#endif
