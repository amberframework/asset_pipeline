// AppKitAccordion — `UI::Accordion` and a standalone `UI::DisclosureGroup`
// as one AppKit view that owns the open section (wave C6a, survey row 48).
//
// A click on a header answers at once on the main thread: the view applies
// the one-open rule (`APSKAccordionRule`), sets every frame once, and hands
// the motion to Core Animation as additive layer animations on
// `spring-smooth`. The closing content stays drawn and clipped while its
// section shrinks, and hides when the move ends. Each header's chevron is
// the shipped `chevron-right` icon (`APSKIconLayer`) and turns a quarter
// turn on the same spring. Under Reduce Motion the change is a 100 ms
// cross-fade. After each click the view fires the open-change token with
// the new index (-1 when every section is closed) or, for a standalone
// disclosure group, the toggle token with 1 or 0.

#if os(macOS)
import AppKit
import Foundation

/// One section's header: a borderless button with the chevron drawn by a
/// shape layer. VoiceOver reads it as a button with its expanded state.
final class APSKAccordionHeader: NSButton {
    let chevron = APSKIconLayer(iconName: .chevronRight)
    let index: Int

    init(title: String, index: Int) {
        self.index = index
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        alignment = .left
        font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        self.title = title
        imagePosition = .noImage
        wantsLayer = true
        layer?.addSublayer(chevron)
        translatesAutoresizingMaskIntoConstraints = true
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let size = APSKAccordionMetrics.chevronSize
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        chevron.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        chevron.position = CGPoint(x: 4 + size / 2, y: bounds.midY)
        CATransaction.commit()
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = self.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
        let text = title as NSString
        let height = text.size(withAttributes: attributes).height
        text.draw(at: NSPoint(x: APSKAccordionMetrics.titleInset, y: (bounds.height - height) / 2), withAttributes: attributes)
        if window?.firstResponder === self && NSApp.isActive {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
            ring.lineWidth = 2
            ring.stroke()
        }
    }

    override func becomeFirstResponder() -> Bool { needsDisplay = true; return super.becomeFirstResponder() }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return super.resignFirstResponder() }

    func showOpen(_ isOpen: Bool) {
        setAccessibilityExpanded(isOpen)
        setAccessibilityValue(isOpen ? "expanded" : "collapsed")
    }

    func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            chevron.tintColor = NSColor.secondaryLabelColor.cgColor
            chevron.accentColor = NSColor.secondaryLabelColor.cgColor
        }
    }
}

/// One section's content: a clipping view that holds the rendered content.
final class APSKAccordionClip: NSView {
    let content: NSView?

    init(content: NSView?) {
        self.content = content
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = true
        if let content {
            content.translatesAutoresizingMaskIntoConstraints = true
            addSubview(content)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// The height the open section needs.
    func openHeight(width: CGFloat) -> CGFloat {
        guard let content else { return 0 }
        return content.fittingSize.height + APSKAccordionMetrics.contentTop + APSKAccordionMetrics.contentBottom
    }

    func layoutContent(width: CGFloat) {
        guard let content else { return }
        let height = content.fittingSize.height
        content.frame = NSRect(x: APSKAccordionMetrics.contentIndent, y: APSKAccordionMetrics.contentTop,
                               width: max(width - APSKAccordionMetrics.contentIndent, 0), height: height)
    }
}

/// The accordion view: headers and clips stacked top to bottom.
final class APSKAppKitAccordionView: NSView {
    private(set) var openIndex: Int?
    /// Bumped on every open-index change; a delayed hide runs only for the
    /// change that scheduled it.
    private(set) var toggleGeneration = 0
    let headers: [APSKAccordionHeader]
    let clips: [APSKAccordionClip]
    let openChangeToken: UInt64
    let toggleToken: UInt64
    /// Set by tests: replaces the platform Reduce Motion read.
    var reduceMotionOverride: Bool?
    /// The motion the last click played, for the per-frame and token tests.
    private(set) var lastMotion: APSKOverlayMotion?
    /// Called after each click with the new open index (tests, specs).
    var onOpenChange: ((Int?) -> Void)?

    init(titles: [String], contents: [NSView?], openIndex: Int?, openChangeToken: UInt64, toggleToken: UInt64) {
        self.headers = titles.enumerated().map { APSKAccordionHeader(title: $0.element, index: $0.offset) }
        self.clips = contents.map { APSKAccordionClip(content: $0) }
        self.openIndex = openIndex.flatMap { (0..<titles.count).contains($0) ? $0 : nil }
        self.openChangeToken = openChangeToken
        self.toggleToken = toggleToken
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        for (header, clip) in zip(headers, clips) {
            header.target = self
            header.action = #selector(headerClicked(_:))
            addSubview(header)
            addSubview(clip)
        }
        setAccessibilityElement(false)
        showOpenState(animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    private var isReduceMotionOn: Bool {
        reduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    override var intrinsicContentSize: NSSize {
        let width = clips.compactMap { $0.content?.fittingSize.width }.max().map { $0 + APSKAccordionMetrics.contentIndent } ?? 240
        let height = sectionFrames(width: width).last.map { $0.clip.maxY } ?? 0
        return NSSize(width: max(width, 240), height: height)
    }

    /// The header and clip frames for the current open index.
    private func sectionFrames(width: CGFloat) -> [(header: NSRect, clip: NSRect)] {
        var y: CGFloat = 0
        var frames: [(header: NSRect, clip: NSRect)] = []
        for (index, clip) in clips.enumerated() {
            let header = NSRect(x: 0, y: y, width: width, height: APSKAccordionMetrics.headerHeight)
            y += header.height
            let height = index == openIndex ? clip.openHeight(width: width) : 0
            let clipFrame = NSRect(x: 0, y: y, width: width, height: height)
            y += height
            frames.append((header, clipFrame))
        }
        return frames
    }

    override func layout() {
        super.layout()
        applyFrames()
    }

    private func applyFrames() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, frame) in sectionFrames(width: bounds.width).enumerated() {
            headers[index].frame = frame.header
            clips[index].frame = frame.clip
            clips[index].layoutContent(width: bounds.width)
        }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        headers.forEach { $0.applyColors() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        headers.forEach { $0.applyColors() }
    }

    @objc private func headerClicked(_ sender: APSKAccordionHeader) {
        clickHeader(at: sender.index)
    }

    /// Applies a click on header `index` at once and plays the motion.
    func clickHeader(at index: Int) {
        guard headers.indices.contains(index) else { return }
        let next = APSKAccordionRule.openIndex(afterClickOn: index, current: openIndex)
        setOpenIndex(next, animated: true)
        if openChangeToken != 0 { CallbackBridge.fire(token: openChangeToken, value: Double(next ?? -1)) }
        if toggleToken != 0 { CallbackBridge.fire(token: toggleToken, value: next == nil ? 0 : 1) }
        onOpenChange?(next)
    }

    func setOpenIndex(_ next: Int?, animated: Bool) {
        guard next != openIndex else { return }
        let closing = openIndex
        toggleGeneration += 1
        let generation = toggleGeneration
        let motion = APSKOverlayMotion.accordion(reduceMotion: isReduceMotionOn)
        var move = APSKLayerGeometryMove()
        let layers = (headers as [NSView] + clips as [NSView]).compactMap(\.layer)
        if animated && motion.moves { move.record(layers) }
        // The views after the accordion, and after each stack around it, move
        // when its height changes; record where they are so they glide on
        // the same spring.
        var siblingMove = APSKLayerGeometryMove()
        let following = followingViews()
        if animated && motion.moves { siblingMove.record(following.views.compactMap(\.layer)) }
        openIndex = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let closing { clips[closing].content?.isHidden = false }
        if let next { clips[next].content?.isHidden = false }
        invalidateIntrinsicContentSize()
        if bounds.width > 0 { applyFrames() }
        showOpenState(animated: animated, motion: motion)
        if animated {
            lastMotion = motion
            if motion.moves {
                move.play(motion, key: "apsk.accordion")
                // The highest container walked lays out once with the new
                // height; each following view then slides from its old place
                // to its new.
                (following.top ?? superview)?.layoutSubtreeIfNeeded()
                siblingMove.playPosition(motion, key: "apsk.accordion.sibling")
            } else if let layer {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = motion.duration
                layer.add(fade, forKey: "apsk.accordion.fade")
            }
        }
        CATransaction.commit()
        // The closing content stays drawn while its clip shrinks, then
        // leaves the accessibility tree.
        guard let closing else { return }
        let hide = { [weak self] in
            guard let self, self.toggleGeneration == generation, self.openIndex != closing else { return }
            self.clips[closing].content?.isHidden = true
        }
        if animated {
            DispatchQueue.main.asyncAfter(deadline: .now() + motion.duration, execute: hide)
        } else {
            hide()
        }
    }

    /// The views that move when the accordion changes height: at each level
    /// up to the nearest scroll view or the window content view, the views
    /// after the accordion (or after the stack that holds it). See
    /// `APSKFollowingViews`.
    func followingViews() -> APSKFollowingViews.Walk<NSView> {
        APSKFollowingViews.walk(from: self as NSView,
                                parent: { $0.superview },
                                orderedChildren: { ($0 as? NSStackView)?.arrangedSubviews ?? $0.subviews },
                                isHidden: { $0.isHidden },
                                isScrollContainer: { $0 is NSClipView || $0 is NSScrollView },
                                isRoot: { $0 === $0.window?.contentView })
    }

    /// The views `followingViews()` glides, nearest level first.
    func followingSiblings() -> [NSView] { followingViews().views }

    private func showOpenState(animated: Bool, motion: APSKOverlayMotion = .crossFade(0)) {
        for (index, header) in headers.enumerated() {
            let isOpen = index == openIndex
            header.showOpen(isOpen)
            if !animated { clips[index].content?.isHidden = !isOpen }
            let angle = APSKAccordionRule.chevronAngle(isOpen: isOpen, yAxisPointsUp: !header.isFlipped)
            let target = CATransform3DMakeRotation(angle, 0, 0, 1)
            let current = header.chevron.transform
            header.chevron.transform = target
            if animated && motion.moves && !CATransform3DEqualToTransform(current, target) {
                let presented = header.chevron.presentation()?.transform ?? current
                let from = atan2(presented.m12, presented.m11)
                header.chevron.add(motion.animation(keyPath: "transform.rotation.z", from: from, to: angle), forKey: "apsk.chevron")
            }
        }
    }
}

/// Builds the accordion. `titles` and `contents` hold `count` entries; a
/// NULL content is an empty section. `openIndex` is -1 when every section
/// is closed. Returns a +1 retained view.
@_cdecl("apsk_make_accordion")
public func apskMakeAccordion(
    _ titles: UnsafePointer<UnsafePointer<CChar>?>,
    _ contents: UnsafePointer<UnsafeMutableRawPointer?>,
    _ count: Int32,
    _ openIndex: Int32,
    _ openChangeToken: UInt64,
    _ toggleToken: UInt64
) -> UnsafeMutableRawPointer {
    let total = Int(max(count, 0))
    let list = (0..<total).map { titles[$0].map { String(cString: $0) } ?? "" }
    let views: [NSView?] = (0..<total).map { index in
        contents[index].map { Unmanaged<NSView>.fromOpaque($0).takeUnretainedValue() }
    }
    let view = APSKAppKitAccordionView(titles: list, contents: views, openIndex: openIndex < 0 ? nil : Int(openIndex),
                                       openChangeToken: openChangeToken, toggleToken: toggleToken)
    return Unmanaged.passRetained(view).toOpaque()
}

/// Clicks header `index` as the person would (native specs, the lane).
/// Returns an `APSKDriveStatus`: 1 when the open section changed, 0 when the
/// view is not an accordion, -1 when `index` names no header.
@_cdecl("apsk_accordion_click_header")
public func apskAccordionClickHeader(_ viewPointer: UnsafeMutableRawPointer, _ index: Int32) -> Int32 {
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    guard let accordion = view as? APSKAppKitAccordionView else { return APSKDriveStatus.wrongView.rawValue }
    let before = accordion.openIndex
    accordion.clickHeader(at: Int(index))
    return APSKDriveStatus.of(changed: accordion.openIndex != before).rawValue
}

/// The open index, -1 when every section is closed or the view is not an
/// accordion.
@_cdecl("apsk_accordion_open_index")
public func apskAccordionOpenIndex(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    guard let accordion = view as? APSKAppKitAccordionView, let index = accordion.openIndex else { return -1 }
    return Int32(index)
}
#endif
