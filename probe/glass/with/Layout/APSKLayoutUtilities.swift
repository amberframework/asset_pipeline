// Layout utilities (BUILD_PLAN wave C2): the native side of
// `UI::View#aspect_ratio`, `UI::View#hit_testing` and
// `UI::AsyncImage#load_priority`.
//
// - An aspect ratio is one Auto Layout constraint at priority 999, so a
//   required size the app sets still wins: width equal to height times the
//   ratio, or, when the view pins one dimension, the other pinned to the size
//   the ratio gives; none when the view already pins both.
// - Pass-through hit testing: UIKit has `isUserInteractionEnabled`. AppKit
//   has no per-view switch, so the view is marked, and a `UI::ZStack` (the
//   only container whose children overlap) is an `APSKOverlayStackView`,
//   which skips marked children when it finds the view under the pointer.
// - The overlay stack also lays its children out (`APSKOverlayLayout`):
//   containers fill it, every other child keeps its natural size and is
//   placed by the ZStack's alignment (centered by default, survey row 67).
// - The async image loader makes and starts its `URLSession` tasks off the
//   main thread at the view's priority, after the main-queue turn that asked
//   for them, decodes off the main thread too, and sets the image on the main
//   queue.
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
    private static var aspectRatioKey: UInt8 = 0

    /// Keeps *view* at *ratio* (width divided by height) with one
    /// constraint at priority 999, so a required size the app sets still
    /// wins. Which constraint depends on the size pins *view* already has
    /// (constants at priority 999 or above, which the renderers set before
    /// the ratio):
    ///
    /// - no pin: width equal to height times the ratio;
    /// - one dimension pinned: the other dimension pinned to the constant
    ///   the ratio gives (a 32-wide image at 16:9 is pinned 18 high). A
    ///   multiplier there links the two dimensions in the engine, which
    ///   then solves the free one against the view's content hugging on
    ///   every mount; the constant decides the same size directly;
    /// - both pinned: none, as on the web, where `aspect-ratio` is ignored
    ///   when width and height are both set. A third constraint there was
    ///   redundant with the two pins, and Auto Layout paid for it with an
    ///   optimization pass on every mount.
    ///
    /// The pins are read now, so pins added later meet the ratio only when
    /// it is set again. Returns the constraint placed, or nil when both
    /// dimensions were pinned. The ratio is recorded either way
    /// (`aspectRatio(of:)`).
    @discardableResult
    public static func setAspectRatio(_ ratio: CGFloat, on view: APSKPlatformView) -> NSLayoutConstraint? {
        for existing in view.constraints where existing.identifier == aspectRatioConstraintIdentifier {
            existing.isActive = false
        }
        objc_setAssociatedObject(view, &aspectRatioKey, NSNumber(value: Double(ratio)), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        view.translatesAutoresizingMaskIntoConstraints = false
        let pinnedWidth = pinnedConstant(of: view, attribute: .width)
        let pinnedHeight = pinnedConstant(of: view, attribute: .height)
        let constraint: NSLayoutConstraint
        switch (pinnedWidth, pinnedHeight) {
        case (.some, .some):
            return nil
        case (.some(let width), nil):
            constraint = view.heightAnchor.constraint(equalToConstant: width / ratio)
        case (nil, .some(let height)):
            constraint = view.widthAnchor.constraint(equalToConstant: height * ratio)
        case (nil, nil):
            constraint = view.widthAnchor.constraint(equalTo: view.heightAnchor, multiplier: ratio)
        }
        constraint.identifier = aspectRatioConstraintIdentifier
        #if canImport(UIKit)
        constraint.priority = UILayoutPriority(999)
        #else
        constraint.priority = NSLayoutConstraint.Priority(999)
        #endif
        constraint.isActive = true
        return constraint
    }

    /// The constant *view* pins its *attribute* (width or height) to at
    /// priority 999 or above, or nil.
    private static func pinnedConstant(of view: APSKPlatformView, attribute: NSLayoutConstraint.Attribute) -> CGFloat? {
        view.constraints.first { pin in
            pin.isActive && pin.firstItem === view && pin.secondItem == nil && pin.firstAttribute == attribute
                && pin.relation == .equal && pin.priority.rawValue >= 999
                && pin.identifier != aspectRatioConstraintIdentifier
        }?.constant
    }

    /// The ratio constraint `setAspectRatio` placed on *view*, if any.
    public static func aspectRatioConstraint(of view: APSKPlatformView) -> NSLayoutConstraint? {
        view.constraints.first { $0.identifier == aspectRatioConstraintIdentifier && $0.isActive }
    }

    /// The ratio last set on *view* with `setAspectRatio`, or nil.
    public static func aspectRatio(of view: APSKPlatformView) -> CGFloat? {
        (objc_getAssociatedObject(view, &aspectRatioKey) as? NSNumber).map { CGFloat($0.doubleValue) }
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

/// The image view a `UI::AsyncImage` mounts as on macOS. A new image of the
/// same size touches only the view's contents.
///
/// A bitmap image the loader decoded (`APSKDecodedImage`), centered and
/// scaled to fit or stretched, with no template, tint or frame, goes
/// straight to the view's layer as its contents, as `NSImageView` would show
/// it: its `CGImage` at the image's own scale, placed by the layer's contents
/// gravity, taken once and shared by the views that show the same image
/// (a one-entry cache). Through `NSImageView`, a new
/// image goes through the cell (`NSImageViewSetObjectValue`) and every view's
/// private image view looks up the image's best representation again in the
/// display pass (`-[_NSSimpleImageView updateLayer]` ->
/// `-[NSImage CGImageForProposedRect:context:hints:]`, which validates its
/// hints by building strings). Row 28 of the tap-latency probe swaps the
/// image of 40 rows on each tap and paid both per row (Round 21 B profile:
/// 33 extra main-thread samples over 30 taps against rerender_120). Any
/// other image goes through `NSImageView`.
///
/// On that path, `NSImageView` invalidates its intrinsic size on every new
/// image, which sends the window through a constraint pass, and it marks
/// itself as needing layout three times
/// (`-[NSImageView _setImageViewHierarchyNeedsLayout:]`, from `updateCell:`
/// and `NSImageViewSetObjectValue`), which sends the window through a layout
/// pass and makes the visible-rows list measure and place the row again
/// (`ap_view_tree_asks_for_layout` in objc_bridge_visible_rows.m), although
/// nothing moved. The image view inside it takes the new image as it is set,
/// so a same-size image needs neither pass: both are kept for an image whose
/// size changes, on either path.
@objc(APSKAsyncImageView)
public final class APSKAsyncImageView: NSImageView {
    /// True while a new image of the old image's size is being set.
    private var keepsItsLayout = false
    /// The image shown as the layer's contents, when it is shown that way.
    private var layerImage: NSImage?

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    public override var image: NSImage? {
        get { layerImage ?? super.image }
        set {
            let oldSize = image?.size
            keepsItsLayout = newValue?.size == oldSize
            defer { keepsItsLayout = false }
            if let newValue, showsAsLayerContents(newValue) {
                if super.image != nil { super.image = nil }
                layerImage = newValue
                applyLayerContents()
                if !keepsItsLayout {
                    invalidateIntrinsicContentSize()
                    needsLayout = true
                }
            } else {
                // Leaving the layer, NSImageView's inner image view is new
                // and must be laid out even for a same-size image.
                let leavesTheLayer = layerImage != nil
                if leavesTheLayer {
                    keepsItsLayout = false
                    layerImage = nil
                    applyLayerContents()
                }
                super.image = newValue
                // NSImageView saw no change of its own image (nil before),
                // so the size it reports changes only if this asks.
                if leavesTheLayer {
                    invalidateIntrinsicContentSize()
                    needsLayout = true
                }
            }
        }
    }

    /// Whether *image* can be shown as the layer's contents with the look
    /// `NSImageView` gives it: a bitmap the loader decoded
    /// (`APSKDecodedImage`, one `CGImage`, no appearance variants), centered
    /// and scaled to fit or stretched. Vector, drawn and asset-catalog
    /// images redraw at the view's size, scale and appearance, and unscaled
    /// images depend on NSImageView's own placement, so they stay with it.
    private func showsAsLayerContents(_ image: NSImage) -> Bool {
        guard image is APSKDecodedImage, imageAlignment == .alignCenter, imageFrameStyle == .none,
              !image.isTemplate, contentTintColor == nil else { return false }
        switch imageScaling {
        case .scaleProportionallyUpOrDown, .scaleAxesIndependently: return true
        default: return false
        }
    }

    /// Sets the image again after a setting that decides how it is shown.
    private func showImageAgain() {
        let shown = image
        layerImage = nil
        applyLayerContents()
        super.image = nil
        image = shown
    }

    public override var imageScaling: NSImageScaling {
        didSet { if image != nil { showImageAgain() } }
    }

    public override var imageAlignment: NSImageAlignment {
        didSet { if image != nil { showImageAgain() } }
    }

    public override var imageFrameStyle: NSImageView.FrameStyle {
        didSet { if image != nil { showImageAgain() } }
    }

    public override var contentTintColor: NSColor? {
        didSet { if image != nil { showImageAgain() } }
    }

    public override var intrinsicContentSize: NSSize {
        guard let layerImage else { return super.intrinsicContentSize }
        return layerImage.size
    }

    public override var wantsUpdateLayer: Bool { true }

    public override func updateLayer() {
        guard layerImage != nil else { return super.updateLayer() }
        applyLayerContents()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        applyLayerContents()
    }

    /// Hands the layer image to the layer (or clears it): its `CGImage` at
    /// the image's own scale, placed by the gravity that matches
    /// `imageScaling`. The 40 rows of row 28 show one image: its `CGImage`
    /// is taken once (`contents(of:)`).
    private func applyLayerContents() {
        guard let layer else { return }
        guard let layerImage, let (contents, scale) = Self.contents(of: layerImage) else {
            if layer.contents != nil { layer.contents = nil }
            return
        }
        layer.contents = contents
        if layer.contentsScale != scale { layer.contentsScale = scale }
        let gravity = Self.gravity(for: imageScaling)
        if layer.contentsGravity != gravity { layer.contentsGravity = gravity }
    }

    /// The image whose `CGImage` was taken last, and that image and scale.
    private static weak var lastImage: NSImage?
    private static var lastContents: (CGImage, CGFloat)?

    /// The `CGImage` of an image with one representation and its scale
    /// (pixels per point), or nil when it has none.
    static func contents(of image: NSImage) -> (CGImage, CGFloat)? {
        if let lastImage, lastImage === image { return lastContents }
        guard image.size.width > 0,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let contents = (cgImage, CGFloat(cgImage.width) / image.size.width)
        lastImage = image
        lastContents = contents
        return contents
    }

    static func gravity(for scaling: NSImageScaling) -> CALayerContentsGravity {
        switch scaling {
        case .scaleAxesIndependently: return .resize
        default: return .resizeAspect
        }
    }

    /// Draws the layer image when the view is drawn rather than displayed
    /// through its layer (`cacheDisplay(in:to:)`, printing).
    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let layerImage else { return }
        let size = layerImage.size
        var rect = bounds
        switch imageScaling {
        case .scaleAxesIndependently:
            break
        default:
            guard size.width > 0, size.height > 0 else { return }
            let factor = min(bounds.width / size.width, bounds.height / size.height)
            let fitted = NSSize(width: size.width * factor, height: size.height * factor)
            rect = NSRect(x: bounds.midX - fitted.width / 2, y: bounds.midY - fitted.height / 2,
                          width: fitted.width, height: fitted.height)
        }
        layerImage.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    public override func invalidateIntrinsicContentSize() {
        guard !keepsItsLayout else { return }
        super.invalidateIntrinsicContentSize()
    }

    /// A layout request made while a same-size image is set is dropped (a
    /// request already pending stays).
    public override var needsLayout: Bool {
        get { super.needsLayout }
        set {
            if newValue && keepsItsLayout { return }
            super.needsLayout = newValue
        }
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

/// One load of an image view (`APSKAsyncImageLoader.load`): the token that
/// marks the view's latest load, and its URL session task, which is made,
/// started and canceled on the loader's task queue. Loads of one URL handed
/// off in the same main-queue turn share one task (`APSKAsyncImageFetch`).
public final class APSKAsyncImageLoad: NSObject {
    /// The task, while it runs (task queue only).
    private var task: URLSessionDataTask?
    /// The fetch whose task the load shares, while it runs (task queue only).
    private var fetch: APSKAsyncImageFetch?
    /// The priority the task was started at (task queue only).
    private var startedPriority: Float?
    /// Whether the task was started on the main thread (task queue only).
    private var startedOnMainThread: Bool?
    /// Set when a newer load replaced this one after its start was handed to
    /// the task queue (task queue only).
    fileprivate private(set) var isCanceled = false
    /// Whether the load's start still waits in the batch of the main-queue
    /// turn that asked for it (main thread only).
    fileprivate var waitsForHandOff = false
    /// Set when a newer load replaced this one while its start still waited
    /// for the hand-off (main thread only); its task is never made.
    fileprivate var isReplacedBeforeHandOff = false
    /// Set on the main queue once the load's result was applied or dropped.
    public private(set) var isFinished = false

    /// The priority the task was started at, or nil before it started
    /// (specs; waits for the task queue, so never call it from that queue).
    var taskPriority: Float? {
        APSKAsyncImageLoader.taskQueue.sync { startedPriority }
    }

    /// Whether the task was started on the main thread, or nil before it
    /// started (specs; same rule as `taskPriority`).
    var taskStartedOnMainThread: Bool? {
        APSKAsyncImageLoader.taskQueue.sync { startedOnMainThread }
    }

    /// Whether the load still holds its task (specs; same rule as
    /// `taskPriority`).
    var holdsItsTask: Bool {
        APSKAsyncImageLoader.taskQueue.sync { task != nil }
    }

    /// Records the task *newFetch* made for this load and its other loads
    /// (task queue only).
    fileprivate func started(_ newTask: URLSessionDataTask, by newFetch: APSKAsyncImageFetch) {
        task = newTask
        fetch = newFetch
        startedPriority = newTask.priority
        startedOnMainThread = Thread.isMainThread
    }

    /// Drops the finished task and its fetch, so the view does not keep
    /// them alive (task queue only).
    fileprivate func taskDidComplete() {
        task = nil
        fetch = nil
    }

    fileprivate func markFinished() {
        isFinished = true
    }

    /// Cancels the load (main thread only). A load whose start still waits
    /// for this turn's hand-off is dropped from it and never makes its task;
    /// otherwise the task is canceled on the task queue, in the same
    /// hand-off as this turn's starts.
    fileprivate func cancel() {
        if waitsForHandOff {
            isReplacedBeforeHandOff = true
            return
        }
        APSKAsyncImageLoader.afterThisTurn(.cancel(self))
    }

    /// Cancels the load (task queue only): the shared task is canceled once
    /// every load of its fetch is.
    fileprivate func cancelTask() {
        isCanceled = true
        fetch?.loadWasCanceled()
    }
}

/// The loads of one URL that a main-queue turn handed off together, and the
/// one URL session task they share: the body is read and decoded once, and
/// every load of the group lands the same image in the same landing block.
/// Row 28 of the tap-latency probe swaps 40 rows to the same URL on each
/// tap: one task, one decode and one image (one layer contents upload)
/// instead of 40. Each load is still its view's own: a load replaced by a
/// newer one drops the shared result, as before.
final class APSKAsyncImageFetch {
    /// A load of the group and how it shows the image (on the main queue).
    typealias Member = (load: APSKAsyncImageLoad, show: (APSKPlatformImage?) -> Void)

    private let url: URL
    /// The highest priority asked for by the group's loads.
    private var priority: Float
    /// The group's loads (main thread until the hand-off, then task queue).
    private var members: [Member]
    /// The shared task, while it runs (task queue only).
    private var task: URLSessionDataTask?

    init(url: URL, member: Member, priority: Float) {
        self.url = url
        self.priority = priority
        members = [member]
    }

    /// Adds a load of the same URL from the same turn (main thread, before
    /// the hand-off).
    func add(_ member: Member, priority newPriority: Float) {
        members.append(member)
        priority = max(priority, newPriority)
    }

    /// Makes and starts the shared task for the loads not canceled by now
    /// (task queue only). A canceled load is finished without a result.
    func start() {
        let canceled = members.filter { $0.load.isCanceled }.map(\.load)
        if !canceled.isEmpty {
            APSKAsyncImageLoader.land { canceled.forEach { $0.markFinished() } }
        }
        let group = members.filter { !$0.load.isCanceled }
        members = group
        guard !group.isEmpty else { return }
        let task = URLSession.shared.dataTask(with: url) { data, response, _ in
            APSKAsyncImageLoader.taskQueue.async { self.taskDidComplete() }
            var image: APSKPlatformImage?
            let succeeded = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? true
            if succeeded, let data { image = APSKAsyncImageLoader.decodedImage(from: data) }
            let shown = image
            APSKAsyncImageLoader.land {
                for member in group {
                    member.show(shown)
                    member.load.markFinished()
                }
            }
        }
        task.priority = priority
        self.task = task
        for member in group { member.load.started(task, by: self) }
        task.resume()
    }

    /// Cancels the shared task once every load of the group is canceled
    /// (task queue only).
    func loadWasCanceled() {
        guard members.allSatisfy({ $0.load.isCanceled }) else { return }
        task?.cancel()
    }

    /// Drops the task and the loads, which hold this fetch while it runs
    /// (task queue only).
    private func taskDidComplete() {
        members.forEach { $0.load.taskDidComplete() }
        members = []
        task = nil
    }
}

/// Loads a remote image into an image view at a `URLSessionTask` priority.
public enum APSKAsyncImageLoader {
    /// Makes, starts and cancels the session tasks, in order, off the main
    /// thread. The first use of `URLSession` sets up the networking stack
    /// (4 to 11 ms on an M-series laptop), which the first screen with an
    /// image would otherwise spend on the main thread before it draws.
    static let taskQueue = DispatchQueue(label: "apsk.async-image.tasks", qos: .userInitiated)

    /// Starts loading *url* into *imageView* and returns the load. Main
    /// thread only. The task is made and started on `taskQueue` once this
    /// main-queue turn ends (`afterThisTurn`), shared with the turn's other
    /// loads of the same URL (`APSKAsyncImageFetch`), the image is decoded on the
    /// session's queue and set on the main queue with the other images that
    /// landed by then (`land`), so neither the request nor the decode runs
    /// on the main thread. Only the view's latest load sets its image: a
    /// load that a newer one replaced is canceled and its result dropped. A
    /// failed load (a transport error, an HTTP status outside 200 to 299, or
    /// a body that is not an image) empties the view, as a view mounted for
    /// that URL would be.
    @discardableResult
    public static func load(_ url: URL, into imageView: APSKPlatformView, priority: Float) -> APSKAsyncImageLoad {
        let load = startLoad(into: imageView)
        let clampedPriority = min(max(priority, 0), 1)
        load.waitsForHandOff = true
        afterThisTurn(.start(load, url, clampedPriority) { [weak imageView] shown in
            guard let imageView, isCurrentLoad(load, of: imageView) else { return }
            setImage(shown, on: imageView)
        })
        return load
    }

    /// Work for `taskQueue` that a main-queue turn asked for.
    enum TurnWork {
        /// Start a load of a URL at a priority; the closure shows its result
        /// (on the main queue).
        case start(APSKAsyncImageLoad, URL, Float, (APSKPlatformImage?) -> Void)
        /// Cancel a load whose start was handed off in an earlier turn.
        case cancel(APSKAsyncImageLoad)
    }

    /// The work asked for in this main-queue turn, in order (main thread only).
    private static var workThisTurn: [TurnWork] = []

    /// Hands *work* to `taskQueue` once the main-queue turn that asked for it
    /// ends, in one block with all the other work that turn asked for. A
    /// screen asks for its images while it mounts; started at once, the
    /// session set-up, the task creation and the decodes of local files ran
    /// beside the mount and slowed it (row 28's first mount, 104 to 120 ms on
    /// an M4 mini). A patch that swaps every row's image cancels and starts
    /// 40 loads in one tap: one block per turn wakes the task queue once,
    /// not once per load. Each image is set on the main queue after the turn
    /// anyway.
    static func afterThisTurn(_ work: TurnWork) {
        workThisTurn.append(work)
        guard workThisTurn.count == 1 else { return }
        DispatchQueue.main.async(execute: handOffThisTurnsWork)
    }

    /// Hands this turn's work to `taskQueue` (main thread only). A load
    /// replaced before its hand-off is finished here, without a task; the
    /// turn's loads of one URL share one fetch.
    private static func handOffThisTurnsWork() {
        let work = workThisTurn
        workThisTurn = []
        var blocks: [() -> Void] = []
        blocks.reserveCapacity(work.count)
        var fetchByURL: [URL: APSKAsyncImageFetch] = [:]
        for item in work {
            switch item {
            case let .start(load, url, priority, show):
                load.waitsForHandOff = false
                if load.isReplacedBeforeHandOff {
                    load.markFinished()
                } else if let fetch = fetchByURL[url] {
                    fetch.add((load, show), priority: priority)
                } else {
                    let fetch = APSKAsyncImageFetch(url: url, member: (load, show), priority: priority)
                    fetchByURL[url] = fetch
                    blocks.append(fetch.start)
                }
            case let .cancel(load):
                blocks.append { load.cancelTask() }
            }
        }
        guard !blocks.isEmpty else { return }
        taskQueue.async { blocks.forEach { $0() } }
    }

    /// Guards `landings`.
    private static let landingLock = NSLock()
    /// The results that landed since the last main-queue block that applies
    /// them (`landingLock` only).
    private static var landings: [() -> Void] = []

    /// Runs *landing* on the main queue, in one block with every other
    /// result that lands before that block runs, so a tap that swaps 40
    /// images sets them in one main-queue block, not 40 (any queue).
    static func land(_ landing: @escaping () -> Void) {
        landingLock.lock()
        landings.append(landing)
        let schedules = landings.count == 1
        landingLock.unlock()
        guard schedules else { return }
        DispatchQueue.main.async {
            landingLock.lock()
            let ready = landings
            landings = []
            landingLock.unlock()
            ready.forEach { $0() }
        }
    }

    /// The view's latest load.
    private static var currentLoadKey: UInt8 = 0

    static func isCurrentLoad(_ load: APSKAsyncImageLoad, of imageView: APSKPlatformView) -> Bool {
        objc_getAssociatedObject(imageView, &currentLoadKey) as? APSKAsyncImageLoad === load
    }

    /// Cancels the view's running load and marks a new one as its latest;
    /// returns the new load. A load that already finished has nothing to
    /// cancel, so it costs the task queue nothing (a patch that swaps every
    /// row's image would otherwise queue 40 empty cancels).
    static func startLoad(into imageView: APSKPlatformView) -> APSKAsyncImageLoad {
        if let running = objc_getAssociatedObject(imageView, &currentLoadKey) as? APSKAsyncImageLoad, !running.isFinished {
            running.cancel()
        }
        let load = APSKAsyncImageLoad()
        objc_setAssociatedObject(imageView, &currentLoadKey, load, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return load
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
        return APSKDecodedImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) * scale,
                                                               height: CGFloat(cgImage.height) * scale))
    }
    #endif
}

#if canImport(AppKit) && !canImport(UIKit)
/// An image `APSKAsyncImageLoader.decodedImage(from:)` made: one decoded
/// `CGImage` and nothing else, so `APSKAsyncImageView` can show it as its
/// layer's contents with the look `NSImageView` gives it.
final class APSKDecodedImage: NSImage {}
#endif

// MARK: - @_cdecl entry points (src/ui/layout/native_host.cr)

private func platformView(_ pointer: UnsafeMutableRawPointer) -> APSKPlatformView {
    Unmanaged<APSKPlatformView>.fromOpaque(pointer).takeUnretainedValue()
}

@_cdecl("apsk_layout_set_aspect_ratio")
public func apskLayoutSetAspectRatio(_ viewPointer: UnsafeMutableRawPointer, _ ratio: Double) {
    APSKLayout.setAspectRatio(CGFloat(ratio), on: platformView(viewPointer))
}

/// The ratio set on the view (`APSKLayout.setAspectRatio`), or 0 when it has none.
@_cdecl("apsk_layout_aspect_ratio")
public func apskLayoutAspectRatio(_ viewPointer: UnsafeMutableRawPointer) -> Double {
    Double(APSKLayout.aspectRatio(of: platformView(viewPointer)) ?? 0)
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
    guard let parsed = APSKAsyncImageURLs.url(from: url) else {
        APSKAsyncImageLoader.showNothing(in: platformView(viewPointer))
        return
    }
    APSKAsyncImageLoader.load(parsed, into: platformView(viewPointer), priority: priority)
}

/// The URL text parsed last and its URL (main thread only). A patch that
/// points every row's image at one new URL (row 28 of the tap-latency probe:
/// 40 rows a tap) parses the text once, not once per row.
enum APSKAsyncImageURLs {
    /// The text parsed last, with its terminating NUL.
    private static var lastText: [CChar] = []
    private static var lastURL: URL?

    /// The URL *text* names, or nil when it does not parse.
    static func url(from text: UnsafePointer<CChar>) -> URL? {
        if !lastText.isEmpty, strcmp(lastText, text) == 0 { return lastURL }
        let parsed = URL(string: String(cString: text))
        lastText = Array(UnsafeBufferPointer(start: text, count: strlen(text) + 1))
        lastURL = parsed
        return parsed
    }
}
