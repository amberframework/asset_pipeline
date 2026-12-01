// APSKCollapsingHeader — the scroll-linked large title of wave C7 (survey
// row 25, approved with the per-frame gate), on macOS and iOS, with
// `APSKCollapsingHeaderRule` (the rule of `UI::CollapsingHeader`).
//
// The scroll view mounts inside a container. The header overlays the top of
// the scroll view, whose top content inset is the expanded height, so the
// content moves one to one with the scroll, as the web's sticky header
// does. An `APSKScrollProgressObserver` turns each scroll offset into a
// progress and, inside one CATransaction with actions off, sets
//
//   - the header's height constraint constant (`height(at:)`),
//   - the title layer's scale transform, anchored at its leading bottom
//     corner (`titleScale(at:)`; the font stays at the expanded size, so no
//     frame lays the text out again),
//   - the tint layer's opacity (the surface color fades in as it collapses).
//
// A frame whose progress has not changed writes nothing. This is main-thread
// work on every scrolled frame: the lane row `effect_25_collapsing_header`
// gates its cost.

import Foundation
import QuartzCore

#if canImport(UIKit)
import UIKit
public typealias APSKCollapsingHeaderBase = UIView
#elseif canImport(AppKit)
import AppKit
public typealias APSKCollapsingHeaderBase = NSView
#endif

/// The header view: a tint layer and a title text layer.
public final class APSKCollapsingHeaderView: APSKCollapsingHeaderBase {
    public let rule: APSKCollapsingHeaderRule
    public let title: String
    /// Points from the header's leading and bottom edges to the title.
    static let titleInsetLeading: CGFloat = 16
    static let titleInsetBottom: CGFloat = 10

    let tintLayer = CALayer()
    let titleLayer = CATextLayer()
    var heightConstraint: NSLayoutConstraint!
    public private(set) var progress: Double = -1
    /// Frames whose progress changed and were written (tests read it).
    public private(set) var writeCount = 0
    #if canImport(AppKit) && !canImport(UIKit)
    weak var scrollView: NSScrollView?
    #endif

    init(title: String, rule: APSKCollapsingHeaderRule) {
        self.title = title
        self.rule = rule
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        #if canImport(AppKit) && !canImport(UIKit)
        wantsLayer = true
        #else
        isUserInteractionEnabled = false
        #endif
        #if canImport(UIKit)
        let host: CALayer = layer
        #else
        guard let host = layer else { return }
        #endif
        host.masksToBounds = true
        tintLayer.opacity = 0
        host.addSublayer(tintLayer)
        let font = Self.titleFont(size: CGFloat(rule.expandedTitleSize))
        titleLayer.font = font
        titleLayer.fontSize = CGFloat(rule.expandedTitleSize)
        titleLayer.string = title
        titleLayer.anchorPoint = Self.bottomAnchor(rightToLeft: false)
        let width = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        titleLayer.bounds = CGRect(x: 0, y: 0, width: width + 2, height: ceil(CGFloat(rule.expandedTitleSize) * 1.25))
        host.addSublayer(titleLayer)
        applyColors()
        heightConstraint = heightAnchor.constraint(equalToConstant: CGFloat(rule.expandedHeight))
        heightConstraint.isActive = true
        setAccessibilityTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Sets the header for *offset* scrolled points. Returns true when it wrote.
    @discardableResult
    public func apply(scrollOffset offset: Double) -> Bool {
        let next = rule.progress(at: offset)
        if next == progress { return false }
        progress = next
        writeCount += 1
        let scale = CGFloat(rule.titleScale(at: next))
        APSKScrollProgressObserver.withoutImplicitAnimation {
            heightConstraint.constant = CGFloat(rule.height(at: next))
            titleLayer.transform = CATransform3DMakeScale(scale, scale, 1)
            tintLayer.opacity = Float(next)
        }
        return true
    }

    /// The header's height constraint constant.
    public var currentHeight: Double { Double(heightConstraint.constant) }

    /// The title layer's scale.
    public var currentTitleScale: Double { Double(titleLayer.transform.m11) }

    /// The tint layer's opacity.
    public var currentTintOpacity: Double { Double(tintLayer.opacity) }

    #if canImport(UIKit)
    /// The title's leading-bottom corner (trailing-bottom in the left-to-right
    /// sense when the layout runs right to left).
    static func bottomAnchor(rightToLeft: Bool) -> CGPoint { CGPoint(x: rightToLeft ? 1 : 0, y: 1) }

    var isRightToLeft: Bool { effectiveUserInterfaceLayoutDirection == .rightToLeft }

    static func titleFont(size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .bold) }

    public override func layoutSubviews() {
        super.layoutSubviews()
        placeLayers()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyColors()
    }

    private func placeLayers() {
        APSKScrollProgressObserver.withoutImplicitAnimation {
            tintLayer.frame = bounds
            let rightToLeft = isRightToLeft
            titleLayer.anchorPoint = Self.bottomAnchor(rightToLeft: rightToLeft)
            titleLayer.position = CGPoint(x: rightToLeft ? bounds.width - Self.titleInsetLeading : Self.titleInsetLeading,
                                          y: bounds.height - Self.titleInsetBottom)
            titleLayer.contentsScale = window?.screen.scale ?? UIScreen.main.scale
        }
    }

    private func applyColors() {
        tintLayer.backgroundColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
        titleLayer.foregroundColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
    }

    private func setAccessibilityTitle() {
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityTraits = .header
    }
    #elseif canImport(AppKit)
    /// An unflipped layer grows up from its bottom edge.
    /// The title's leading-bottom corner in an unflipped layer, which grows
    /// up from its bottom edge (the right-hand corner right to left).
    static func bottomAnchor(rightToLeft: Bool) -> CGPoint { CGPoint(x: rightToLeft ? 1 : 0, y: 0) }

    var isRightToLeft: Bool { userInterfaceLayoutDirection == .rightToLeft }

    static func titleFont(size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .bold) }

    public override var isFlipped: Bool { false }

    public override func layout() {
        super.layout()
        placeLayers()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        placeLayers()
    }

    /// Scrolling over the header scrolls the content under it.
    public override func scrollWheel(with event: NSEvent) {
        if let scrollView { scrollView.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }

    private func placeLayers() {
        APSKScrollProgressObserver.withoutImplicitAnimation {
            tintLayer.frame = bounds
            let rightToLeft = isRightToLeft
            titleLayer.anchorPoint = Self.bottomAnchor(rightToLeft: rightToLeft)
            titleLayer.position = CGPoint(x: rightToLeft ? bounds.width - Self.titleInsetLeading : Self.titleInsetLeading,
                                          y: Self.titleInsetBottom)
            titleLayer.contentsScale = window?.backingScaleFactor ?? 2
        }
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            tintLayer.backgroundColor = NSColor.windowBackgroundColor.cgColor
            titleLayer.foregroundColor = NSColor.labelColor.cgColor
        }
    }

    private func setAccessibilityTitle() {
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(title)
    }
    #endif
}

/// Builds the container: *scrollView* fills it, the header overlays its top,
/// and the scroll view's top content inset is the expanded height.
enum APSKCollapsingHeaderContainer {
    #if canImport(UIKit)
    static func make(scrollView: UIScrollView, header: APSKCollapsingHeaderView) -> UIView {
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scrollView)
        container.addSubview(header)
        pin(scrollView: scrollView, header: header, in: container)
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.contentInset.top = CGFloat(header.rule.expandedHeight)
        scrollView.verticalScrollIndicatorInsets.top = CGFloat(header.rule.collapsedHeight)
        scrollView.contentOffset = CGPoint(x: 0, y: -CGFloat(header.rule.expandedHeight))
        APSKScrollProgressObserver.attach(to: scrollView) { [weak header] offset in header?.apply(scrollOffset: offset) }
        return container
    }

    private static func pin(scrollView: UIView, header: UIView, in container: UIView) {
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            header.topAnchor.constraint(equalTo: container.topAnchor),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
    }

    static func header(in view: UIView) -> APSKCollapsingHeaderView? {
        view.subviews.lazy.compactMap { $0 as? APSKCollapsingHeaderView }.first
    }
    #elseif canImport(AppKit)
    static func make(scrollView: NSScrollView, header: APSKCollapsingHeaderView) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scrollView)
        container.addSubview(header, positioned: .above, relativeTo: scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            header.topAnchor.constraint(equalTo: container.topAnchor),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        header.scrollView = scrollView
        // The content starts under the expanded header. The renderer pins the
        // document's top to the clip view's top, which a top content inset
        // fights in a window (the document follows the clip view's bounds), so
        // a content stack gets the room as top padding inside it instead; the
        // scroll offset is then the plain one and the content moves one to one.
        if let stack = scrollView.documentView as? NSStackView {
            stack.edgeInsets.top += CGFloat(header.rule.expandedHeight)
        } else {
            scrollView.automaticallyAdjustsContentInsets = false
            scrollView.contentInsets = NSEdgeInsets(top: CGFloat(header.rule.expandedHeight), left: 0, bottom: 0, right: 0)
        }
        scrollView.scrollerInsets = NSEdgeInsets(top: CGFloat(header.rule.collapsedHeight), left: 0, bottom: 0, right: 0)
        APSKScrollProgressObserver.attach(to: scrollView) { [weak header] offset in header?.apply(scrollOffset: offset) }
        return container
    }

    static func header(in view: NSView) -> APSKCollapsingHeaderView? {
        view.subviews.lazy.compactMap { $0 as? APSKCollapsingHeaderView }.first
    }
    #endif
}

// MARK: - C entry points

/// Wraps *scrollView* (the caller's +1, which this consumes) in a container
/// with a collapsing header titled *title*; returns the +1 retained
/// container. NULL (and the scroll view released) when the heights are
/// invalid.
@_cdecl("apsk_make_collapsing_header_container")
public func apskMakeCollapsingHeaderContainer(_ scrollViewPointer: UnsafeMutableRawPointer, _ title: UnsafePointer<CChar>,
                                              _ expandedHeight: Double, _ collapsedHeight: Double,
                                              _ expandedTitleSize: Double, _ collapsedTitleSize: Double) -> UnsafeMutableRawPointer? {
    let retained = Unmanaged<APSKPlatformScrollView>.fromOpaque(scrollViewPointer).takeRetainedValue()
    guard let rule = try? APSKCollapsingHeaderRule(expandedHeight: expandedHeight, collapsedHeight: collapsedHeight,
                                                   expandedTitleSize: expandedTitleSize,
                                                   collapsedTitleSize: collapsedTitleSize) else { return nil }
    let header = APSKCollapsingHeaderView(title: String(cString: title), rule: rule)
    let container = APSKCollapsingHeaderContainer.make(scrollView: retained, header: header)
    return Unmanaged.passRetained(container).toOpaque()
}

/// Writes the header's progress, height, title scale and tint opacity into
/// *out* (4 values). Returns 1 for a collapsing header container, else 0.
@_cdecl("apsk_collapsing_header_state")
public func apskCollapsingHeaderState(_ view: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    let container = Unmanaged<APSKCollapsingHeaderBase>.fromOpaque(view).takeUnretainedValue()
    guard let header = APSKCollapsingHeaderContainer.header(in: container) else { return 0 }
    out[0] = header.progress
    out[1] = header.currentHeight
    out[2] = header.currentTitleScale
    out[3] = header.currentTintOpacity
    return 1
}

#if canImport(AppKit) && !canImport(UIKit)
/// The tap-latency lane's drive for row 25: an animated scroll of the
/// container's scroll view by half the collapse distance per tap
/// (0, d/2, d, d/2, 0, ...), so the header changes on every tap and its
/// observer runs on each frame of the scroll.
/// Returns an `APSKDriveStatus`.
@_cdecl("apsk_collapsing_header_drive")
public func apskCollapsingHeaderDrive(_ view: UnsafeMutableRawPointer, _ tapNumber: Int32) -> Int32 {
    let container = Unmanaged<NSView>.fromOpaque(view).takeUnretainedValue()
    guard let header = APSKCollapsingHeaderContainer.header(in: container),
          let scrollView = header.scrollView else { return APSKDriveStatus.wrongView.rawValue }
    // Half the collapse distance per tap, 0 -> distance -> 0, so every tap
    // changes the progress; animated, so the header's observer runs on the
    // frames of the scroll.
    let step = header.rule.collapseDistance / 2
    let target = Double(APSKScrollDrive.pingPong(Int(tapNumber), stepsEachWay: 2)) * step
    let changes = header.rule.progress(at: target) != header.progress
    APSKScrollGeometry.animateScroll(scrollView, to: target, isHorizontal: false, duration: APSKScrollDrive.scrollDuration)
    return APSKDriveStatus.of(changed: changes).rawValue
}
#endif
