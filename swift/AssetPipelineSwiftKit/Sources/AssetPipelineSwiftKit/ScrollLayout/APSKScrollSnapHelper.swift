// APSKScrollSnapHelper — scroll snap and scroll padding of wave C7 (survey
// rows 39 and 69) on macOS and iOS, with `APSKScrollSnapRule` (the rule of
// `UI::ScrollSnapTarget`).
//
// macOS: one `NSScrollView.didEndLiveScrollNotification` observer per
// scroll view, created at mount. When a live scroll ends (after momentum),
// the helper reads the content stack's children's frames (placeholder rows
// of a visible-rows list included), picks the target and moves there: the
// scroll position lands at once, and an additive `spring-snappy` spring on
// the document view's layer carries the content from where it was, run by
// Core Animation. Under Reduce Motion it lands in one step.
//
// iOS: `scrollViewWillEndDragging(_:withVelocity:targetContentOffset:)`
// replaces the target with the snapped one; the system deceleration
// carries the scroll there.

import Foundation
import QuartzCore

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public final class APSKScrollSnapHelper: NSObject {
    public let snap: APSKScrollSnap
    public let align: APSKScrollSnapAlign
    public let leadingPadding: Double
    public let trailingPadding: Double
    public let isHorizontal: Bool
    private weak var scrollView: APSKPlatformScrollView?
    #if canImport(AppKit) && !canImport(UIKit)
    private var token: NSObjectProtocol?
    #endif

    init(scrollView: APSKPlatformScrollView, snap: APSKScrollSnap, align: APSKScrollSnapAlign,
         leadingPadding: Double, trailingPadding: Double, isHorizontal: Bool) {
        self.scrollView = scrollView
        self.snap = snap
        self.align = align
        self.leadingPadding = leadingPadding
        self.trailingPadding = trailingPadding
        self.isHorizontal = isHorizontal
        super.init()
    }

    /// Attaches a snap helper to *scrollView* for as long as it lives.
    @discardableResult
    public static func attach(to scrollView: APSKPlatformScrollView, snap: APSKScrollSnap, align: APSKScrollSnapAlign,
                              leadingPadding: Double, trailingPadding: Double,
                              isHorizontal: Bool) -> APSKScrollSnapHelper {
        let helper = APSKScrollSnapHelper(scrollView: scrollView, snap: snap, align: align, leadingPadding: leadingPadding,
                                          trailingPadding: trailingPadding, isHorizontal: isHorizontal)
        #if canImport(UIKit)
        APSKScrollDelegateHub.hub(for: scrollView).snapHelper = helper
        #elseif canImport(AppKit)
        helper.token = NotificationCenter.default.addObserver(
            forName: NSScrollView.didEndLiveScrollNotification, object: scrollView, queue: nil
        ) { [weak helper] _ in helper?.settle() }
        APSKScrollGeometry.retain(helper, on: scrollView)
        #endif
        return helper
    }

    /// The rule for the scroll view's current viewport.
    func rule(for scrollView: APSKPlatformScrollView) -> APSKScrollSnapRule {
        APSKScrollSnapRule(snap: snap, align: align,
                           viewportLength: APSKScrollGeometry.viewportLength(of: scrollView, isHorizontal: isHorizontal),
                           leadingPadding: leadingPadding, trailingPadding: trailingPadding)
    }

    /// Where the scroll view rests if a scroll stops at *offset*.
    func targetOffset(restingAt offset: Double, in scrollView: APSKPlatformScrollView) -> Double {
        rule(for: scrollView).targetOffset(
            restingOffset: offset,
            childEdges: APSKScrollGeometry.childEdges(of: scrollView, isHorizontal: isHorizontal),
            contentLength: APSKScrollGeometry.contentLength(of: scrollView, isHorizontal: isHorizontal)
        )
    }

    #if canImport(UIKit)
    /// The system's deceleration target, snapped.
    func targetContentOffset(for proposed: CGPoint) -> CGPoint {
        guard let scrollView else { return proposed }
        let inset = scrollView.adjustedContentInset
        let resting = Double(isHorizontal ? proposed.x + inset.left : proposed.y + inset.top)
        let target = targetOffset(restingAt: resting, in: scrollView)
        return isHorizontal ? CGPoint(x: CGFloat(target) - inset.left, y: proposed.y)
                            : CGPoint(x: proposed.x, y: CGFloat(target) - inset.top)
    }
    #elseif canImport(AppKit)
    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }

    /// Moves the scroll view to its snap target after a live scroll ended.
    /// Returns true when it moved.
    @discardableResult
    func settle() -> Bool {
        guard let scrollView else { return false }
        let current = APSKScrollGeometry.offset(of: scrollView, isHorizontal: isHorizontal)
        let target = targetOffset(restingAt: current, in: scrollView)
        guard abs(target - current) >= 0.5 else { return false }
        APSKScrollGeometry.scroll(scrollView, to: target, isHorizontal: isHorizontal)
        if !APSKEffectPlatform.isReduceMotionOn() {
            springContent(of: scrollView, from: target - current)
        }
        return true
    }

    /// The content was *distance* points short of the target along the axis:
    /// an additive spring on the document layer starts it there and lets it
    /// settle at zero displacement. Core Animation runs it; the main thread
    /// does no per-frame work.
    private func springContent(of scrollView: NSScrollView, from distance: Double) {
        guard let document = scrollView.documentView else { return }
        document.wantsLayer = true
        guard let layer = document.layer else { return }
        let spring = AssetPipelineMotion.springSnappy.makeAnimation(keyPath: "position")
        spring.isAdditive = true
        let flips = scrollView.contentView.isFlipped
        // Right to left, a larger offset moves the content toward the right.
        let sideways = APSKScrollGeometry.isRightToLeft(scrollView, isHorizontal: isHorizontal) ? -distance : distance
        let displacement = isHorizontal ? CGPoint(x: sideways, y: 0)
                                        : CGPoint(x: 0, y: flips ? distance : -distance)
        spring.fromValue = NSValue(point: displacement)
        spring.toValue = NSValue(point: .zero)
        layer.add(spring, forKey: "apsk.scrollSnap")
    }
    #endif
}

// MARK: - C entry points (the Crystal renderers and the lane)

#if canImport(UIKit)
private func scrollViewFrom(_ pointer: UnsafeMutableRawPointer) -> UIScrollView? {
    Unmanaged<UIView>.fromOpaque(pointer).takeUnretainedValue() as? UIScrollView
}
#elseif canImport(AppKit)
private func scrollViewFrom(_ pointer: UnsafeMutableRawPointer) -> NSScrollView? {
    APSKScrollGeometry.scrollView(in: Unmanaged<NSView>.fromOpaque(pointer).takeUnretainedValue())
}
#endif

/// Attaches the snap rule to a scroll view at mount. *snap* and *align* are
/// `APSKScrollSnap` / `APSKScrollSnapAlign` raw values; the paddings run
/// along the scroll axis; *horizontal* is 1 for a sideways-only scroller.
/// Returns 1 when attached, 0 when *view* holds no scroll view.
@_cdecl("apsk_scroll_view_attach_snap")
public func apskScrollViewAttachSnap(_ view: UnsafeMutableRawPointer, _ snap: Int32, _ align: Int32,
                                     _ leadingPadding: Double, _ trailingPadding: Double, _ horizontal: Int32) -> Int32 {
    guard let scrollView = scrollViewFrom(view),
          let snapKind = APSKScrollSnap(rawValue: snap), snapKind != .none else { return 0 }
    APSKScrollSnapHelper.attach(to: scrollView, snap: snapKind, align: APSKScrollSnapAlign(rawValue: align) ?? .start,
                                leadingPadding: leadingPadding, trailingPadding: trailingPadding,
                                isHorizontal: horizontal != 0)
    return 1
}

/// The scroll offset of the scroll view at or inside *view*, from the
/// content's leading edge along the axis (*horizontal* 1 for sideways).
@_cdecl("apsk_scroll_view_offset")
public func apskScrollViewOffset(_ view: UnsafeMutableRawPointer, _ horizontal: Int32) -> Double {
    guard let scrollView = scrollViewFrom(view) else { return -1 }
    return APSKScrollGeometry.offset(of: scrollView, isHorizontal: horizontal != 0)
}

#if canImport(AppKit) && !canImport(UIKit)
/// Acts as a person's scroll would on macOS: starts a live scroll, moves the
/// scroll view at or inside *view* to *offset*, and ends the live scroll,
/// so an attached snap helper settles. Returns an `APSKDriveStatus`: drove
/// when the scroll or the settle moved the view.
@_cdecl("apsk_scroll_view_live_scroll_to")
public func apskScrollViewLiveScrollTo(_ view: UnsafeMutableRawPointer, _ offset: Double, _ horizontal: Int32) -> Int32 {
    guard let scrollView = scrollViewFrom(view) else { return APSKDriveStatus.wrongView.rawValue }
    let isHorizontal = horizontal != 0
    let before = APSKScrollGeometry.offset(of: scrollView, isHorizontal: isHorizontal)
    NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scrollView)
    APSKScrollGeometry.scroll(scrollView, to: offset, isHorizontal: isHorizontal)
    let scrolled = APSKScrollGeometry.offset(of: scrollView, isHorizontal: isHorizontal)
    NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: scrollView)
    let after = APSKScrollGeometry.offset(of: scrollView, isHorizontal: isHorizontal)
    // Moved by the scroll, by the settle, or both (a settle can land back
    // where the last one did).
    return APSKDriveStatus.of(changed: abs(scrolled - before) >= 0.5 || abs(after - scrolled) >= 0.5).rawValue
}

/// Moves the scroll view at or inside *view* to *offset* with no live
/// scroll (no snap): the scroll a program makes. Returns an `APSKDriveStatus`.
@_cdecl("apsk_scroll_view_scroll_to")
public func apskScrollViewScrollTo(_ view: UnsafeMutableRawPointer, _ offset: Double, _ horizontal: Int32) -> Int32 {
    guard let scrollView = scrollViewFrom(view) else { return APSKDriveStatus.wrongView.rawValue }
    let isHorizontal = horizontal != 0
    let before = APSKScrollGeometry.offset(of: scrollView, isHorizontal: isHorizontal)
    APSKScrollGeometry.scroll(scrollView, to: offset, isHorizontal: isHorizontal)
    let after = APSKScrollGeometry.offset(of: scrollView, isHorizontal: isHorizontal)
    return APSKDriveStatus.of(changed: abs(after - before) >= 0.5).rawValue
}

/// The tap-latency lane's visible-rows scroll: moves the scroll view that
/// encloses *view* (the probe screen's own list) by *step* points per tap,
/// down to the end and back up, so visible-row mounting runs on every tap.
/// Returns an `APSKDriveStatus`.
@_cdecl("apsk_scroll_enclosing_step")
public func apskScrollEnclosingStep(_ view: UnsafeMutableRawPointer, _ tapNumber: Int32, _ step: Double) -> Int32 {
    let leaf = Unmanaged<NSView>.fromOpaque(view).takeUnretainedValue()
    guard let scrollView = leaf.enclosingScrollView, step > 0 else { return APSKDriveStatus.wrongView.rawValue }
    let range = max(APSKScrollGeometry.contentLength(of: scrollView, isHorizontal: false)
        - APSKScrollGeometry.viewportLength(of: scrollView, isHorizontal: false), 0)
    let stepsEachWay = max(Int(range / step), 1)
    let target = min(Double(APSKScrollDrive.pingPong(Int(tapNumber), stepsEachWay: stepsEachWay)) * step, range)
    let before = APSKScrollGeometry.offset(of: scrollView, isHorizontal: false)
    // Animated as a person's scroll is, so visible-row mounting runs on the
    // frames of the scroll, not in one jump.
    APSKScrollGeometry.animateScroll(scrollView, to: target, isHorizontal: false, duration: APSKScrollDrive.scrollDuration)
    return APSKDriveStatus.of(changed: abs(target - before) >= 0.5).rawValue
}
#endif

/// Tap-number patterns for the lane's scroll drives.
public enum APSKScrollDrive {
    /// How long each driven scroll animates: about a trackpad flick's
    /// settle, so the observers run on most frames of the lane's 300 ms taps.
    public static let scrollDuration: TimeInterval = 0.25

    /// 0, 1, ..., n, n-1, ..., 1, 0, 1, ...: tap *tapNumber* of a walk that
    /// goes *stepsEachWay* steps out and back.
    public static func pingPong(_ tapNumber: Int, stepsEachWay: Int) -> Int {
        let period = max(stepsEachWay, 1) * 2
        let phase = ((tapNumber % period) + period) % period
        return phase <= period / 2 ? phase : period - phase
    }
}
