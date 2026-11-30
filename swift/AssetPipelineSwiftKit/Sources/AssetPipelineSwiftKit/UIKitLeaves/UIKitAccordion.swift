// UIKitAccordion — `UI::Accordion` and a standalone `UI::DisclosureGroup`
// on iOS: the UIKit counterpart of AppKitLeaves/AppKitAccordion.swift, on
// the same rules (`APSKAccordionRule`, `APSKOverlayMotion`) and the same
// C entry points.

#if os(iOS)
import Foundation
import UIKit

final class APSKUIKitAccordionHeader: UIButton {
    let chevron = APSKIconLayer(iconName: .chevronRight)
    let index: Int

    init(title: String, index: Int) {
        self.index = index
        super.init(frame: .zero)
var configuration = UIButton.Configuration.plain()
configuration.title = title
configuration.baseForegroundColor = .label
configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: APSKAccordionMetrics.titleInset, bottom: 0, trailing: 0)
configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
    var next = attributes
    next.font = UIFont.preferredFont(forTextStyle: .body).withWeight(.medium)
    return next
}
self.configuration = configuration
contentHorizontalAlignment = .leading
        layer.addSublayer(chevron)
        accessibilityLabel = title
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = APSKAccordionMetrics.chevronSize
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        chevron.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        chevron.position = CGPoint(x: 4 + size / 2, y: bounds.midY)
        let color = UIColor.secondaryLabel.resolvedColor(with: traitCollection).cgColor
        chevron.tintColor = color
        chevron.accentColor = color
        CATransaction.commit()
    }

    func showOpen(_ isOpen: Bool) {
        accessibilityValue = isOpen ? "expanded" : "collapsed"
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: pointSize, weight: weight)
    }
}

final class APSKUIKitAccordionClip: UIView {
    let content: UIView?

    init(content: UIView?) {
        self.content = content
        super.init(frame: .zero)
        clipsToBounds = true
        if let content {
            content.translatesAutoresizingMaskIntoConstraints = true
            addSubview(content)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func contentHeight(width: CGFloat) -> CGFloat {
        guard let content else { return 0 }
        let target = CGSize(width: max(width - APSKAccordionMetrics.contentIndent, 0), height: UIView.layoutFittingCompressedSize.height)
        return content.systemLayoutSizeFitting(target, withHorizontalFittingPriority: .required,
                                               verticalFittingPriority: .fittingSizeLevel).height
    }

    func openHeight(width: CGFloat) -> CGFloat {
        guard content != nil else { return 0 }
        return contentHeight(width: width) + APSKAccordionMetrics.contentTop + APSKAccordionMetrics.contentBottom
    }

    func layoutContent(width: CGFloat) {
        guard let content else { return }
        content.frame = CGRect(x: APSKAccordionMetrics.contentIndent, y: APSKAccordionMetrics.contentTop,
                               width: max(width - APSKAccordionMetrics.contentIndent, 0), height: contentHeight(width: width))
    }
}

final class APSKUIKitAccordionView: UIView {
    private(set) var openIndex: Int?
    /// Bumped on every open-index change; a delayed hide runs only for the
    /// change that scheduled it.
    private(set) var toggleGeneration = 0
    let headers: [APSKUIKitAccordionHeader]
    let clips: [APSKUIKitAccordionClip]
    let openChangeToken: UInt64
    let toggleToken: UInt64
    var reduceMotionOverride: Bool?
    private(set) var lastMotion: APSKOverlayMotion?

    init(titles: [String], contents: [UIView?], openIndex: Int?, openChangeToken: UInt64, toggleToken: UInt64) {
        headers = titles.enumerated().map { APSKUIKitAccordionHeader(title: $0.element, index: $0.offset) }
        clips = contents.map { APSKUIKitAccordionClip(content: $0) }
        self.openIndex = openIndex.flatMap { (0..<titles.count).contains($0) ? $0 : nil }
        self.openChangeToken = openChangeToken
        self.toggleToken = toggleToken
        super.init(frame: .zero)
        for (header, clip) in zip(headers, clips) {
            header.addTarget(self, action: #selector(headerTapped(_:)), for: .touchUpInside)
            addSubview(header)
            addSubview(clip)
        }
        showOpenState(animated: false, motion: .crossFade(0))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var isReduceMotionOn: Bool { reduceMotionOverride ?? UIAccessibility.isReduceMotionEnabled }

    private func sectionFrames(width: CGFloat) -> [(header: CGRect, clip: CGRect)] {
        var y: CGFloat = 0
        return clips.enumerated().map { index, clip in
            let header = CGRect(x: 0, y: y, width: width, height: 44)
            y += header.height
            let height = index == openIndex ? clip.openHeight(width: width) : 0
            let frame = CGRect(x: 0, y: y, width: width, height: height)
            y += height
            return (header, frame)
        }
    }

    override var intrinsicContentSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : 320
        return CGSize(width: UIView.noIntrinsicMetric, height: sectionFrames(width: width).last?.clip.maxY ?? 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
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

    @objc private func headerTapped(_ sender: APSKUIKitAccordionHeader) { clickHeader(at: sender.index) }

    func clickHeader(at index: Int) {
        guard headers.indices.contains(index) else { return }
        let next = APSKAccordionRule.openIndex(afterClickOn: index, current: openIndex)
        setOpenIndex(next, animated: true)
        if openChangeToken != 0 { CallbackBridge.fire(token: openChangeToken, value: Double(next ?? -1)) }
        if toggleToken != 0 { CallbackBridge.fire(token: toggleToken, value: next == nil ? 0 : 1) }
    }

    func setOpenIndex(_ next: Int?, animated: Bool) {
        guard next != openIndex else { return }
        let closing = openIndex
        toggleGeneration += 1
        let generation = toggleGeneration
        let motion = APSKOverlayMotion.accordion(reduceMotion: isReduceMotionOn)
        var move = APSKLayerGeometryMove()
        if animated && motion.moves { move.record((headers as [UIView] + clips as [UIView]).map(\.layer)) }
        // The views after the accordion, and after each stack around it, move
        // when its height changes; record where they are so they glide on
        // the same spring (as on macOS).
        var siblingMove = APSKLayerGeometryMove()
        let following = followingViews()
        if animated && motion.moves { siblingMove.record(following.views.map(\.layer)) }
        openIndex = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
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
                (following.top ?? superview)?.layoutIfNeeded()
                siblingMove.playPosition(motion, key: "apsk.accordion.sibling")
            } else {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = motion.duration
                layer.add(fade, forKey: "apsk.accordion.fade")
            }
        }
        CATransaction.commit()
        guard let closing else { return }
        let delay = animated ? motion.duration : 0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.toggleGeneration == generation, self.openIndex != closing else { return }
            self.clips[closing].content?.isHidden = true
        }
    }

    /// The views that move when the accordion changes height: at each level
    /// up to the nearest scroll view or the view controller's view, the
    /// views after the accordion (or after the stack that holds it). See
    /// `APSKFollowingViews`.
    func followingViews() -> APSKFollowingViews.Walk<UIView> {
        APSKFollowingViews.walk(from: self as UIView,
                                parent: { $0.superview },
                                orderedChildren: { ($0 as? UIStackView)?.arrangedSubviews ?? $0.subviews },
                                isHidden: { $0.isHidden },
                                isScrollContainer: { $0 is UIScrollView },
                                isRoot: { $0 is UIWindow || $0.next is UIViewController })
    }

    private func showOpenState(animated: Bool, motion: APSKOverlayMotion) {
        for (index, header) in headers.enumerated() {
            let isOpen = index == openIndex
            header.showOpen(isOpen)
            if !animated { clips[index].content?.isHidden = !isOpen }
            let angle = APSKAccordionRule.chevronAngle(isOpen: isOpen, yAxisPointsUp: false)
            let current = header.chevron.presentation()?.transform ?? header.chevron.transform
            let target = CATransform3DMakeRotation(angle, 0, 0, 1)
            header.chevron.transform = target
            if animated && motion.moves && !CATransform3DEqualToTransform(current, target) {
                header.chevron.add(motion.animation(keyPath: "transform.rotation.z", from: atan2(current.m12, current.m11), to: angle),
                                   forKey: "apsk.chevron")
            }
        }
    }
}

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
    let views: [UIView?] = (0..<total).map { contents[$0].map { Unmanaged<UIView>.fromOpaque($0).takeUnretainedValue() } }
    let view = APSKUIKitAccordionView(titles: list, contents: views, openIndex: openIndex < 0 ? nil : Int(openIndex),
                                      openChangeToken: openChangeToken, toggleToken: toggleToken)
    return Unmanaged.passRetained(view).toOpaque()
}

/// Taps header `index` as the person would. Returns an `APSKDriveStatus`
/// (see the AppKit twin).
@_cdecl("apsk_accordion_click_header")
public func apskAccordionClickHeader(_ viewPointer: UnsafeMutableRawPointer, _ index: Int32) -> Int32 {
    guard let accordion = Unmanaged<UIView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKUIKitAccordionView else {
        return APSKDriveStatus.wrongView.rawValue
    }
    let before = accordion.openIndex
    accordion.clickHeader(at: Int(index))
    return APSKDriveStatus.of(changed: accordion.openIndex != before).rawValue
}

@_cdecl("apsk_accordion_open_index")
public func apskAccordionOpenIndex(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    guard let view = Unmanaged<UIView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKUIKitAccordionView,
          let index = view.openIndex else { return -1 }
    return Int32(index)
}
#endif
