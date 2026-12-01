// UIKitToast — `UI::Snackbar` on iOS: the UIKit counterpart of
// AppKitLeaves/AppKitToast.swift, on the same countdown
// (`APSKToastCountdown`), motion (`APSKOverlayMotion`) and C entry points.
// Touch has no hover, so the countdown pauses only while VoiceOver focus
// (watched through `UIAccessibility.elementFocusedNotification`) or keyboard
// focus (`didUpdateFocus(in:with:)`) sits on the message or a button inside
// the toast, and resumes with the time that was left when it leaves. A
// presented toast waits until it is in a window, then announces its message.

#if os(iOS)
import Foundation
import LinkPresentation
import UIKit

final class APSKUIKitToastView: UIView {
    let messageLabel = UILabel()
    let actionButton: UIButton?
    let closeButton: UIButton?
    let closeIcon = APSKIconLayer(iconName: .close)
    let closeToken: UInt64
    let actionToken: UInt64
    let dismissToken: UInt64
    private(set) var countdown: APSKToastCountdown?
    private(set) var isShown = false
    private(set) var isLeaving = false
    /// `present()` ran before the toast was in a window; it comes in when
    /// it is mounted.
    private(set) var isPresentPending = false
    /// Shown and not leaving, or waiting for a window to come in.
    var isUp: Bool { (isShown && !isLeaving) || isPresentPending }
    /// The host hid the view (`UI::View#hidden`); presenting keeps it hidden.
    private(set) var isHiddenByHost = false
    private var isChangingVisibility = false
    /// The last message posted as an accessibility announcement (tests).
    private(set) var lastAnnouncement: String?
    /// VoiceOver or keyboard focus on the message or a button pauses the
    /// countdown.
    private(set) lazy var focus = APSKToastFocus { [weak self] inside in self?.countdown?.setFocusInside(inside) }
    var reduceMotionOverride: Bool?
    private(set) var lastMotion: APSKOverlayMotion?

    init(message: String, actionLabel: String?, closeLabel: String?, dismissAfter: TimeInterval,
         closeToken: UInt64, actionToken: UInt64, dismissToken: UInt64) {
        actionButton = actionLabel.map { label in
            let button = UIButton(type: .system)
            button.setTitle(label, for: .normal)
            button.titleLabel?.font = UIFont.preferredFont(forTextStyle: .subheadline).withSemibold()
            return button
        }
        closeButton = closeLabel.map { label in
            let button = UIButton(type: .custom)
            button.accessibilityLabel = label
            return button
        }
        self.closeToken = closeToken
        self.actionToken = actionToken
        self.dismissToken = dismissToken
        super.init(frame: .zero)
        layer.cornerRadius = APSKToastMetrics.cornerRadius
        layer.cornerCurve = .continuous
        messageLabel.text = message
        messageLabel.numberOfLines = 2
        messageLabel.font = UIFont.preferredFont(forTextStyle: .subheadline)
        addSubview(messageLabel)
        if let actionButton {
            actionButton.addTarget(self, action: #selector(actionTapped), for: .touchUpInside)
            addSubview(actionButton)
        }
        if let closeButton {
            closeButton.layer.addSublayer(closeIcon)
            closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
            addSubview(closeButton)
        }
        if dismissAfter > 0 {
            countdown = APSKToastCountdown(total: dismissAfter) { [weak self] in self?.leave(.timeout) }
        }
        accessibilityLabel = message
        setVisible(false)
        NotificationCenter.default.addObserver(self, selector: #selector(accessibilityFocusMoved(_:)),
                                               name: UIAccessibility.elementFocusedNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var isReduceMotionOn: Bool { reduceMotionOverride ?? UIAccessibility.isReduceMotionEnabled }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: max(APSKToastMetrics.minHeight, messageLabel.intrinsicContentSize.height + 24))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let surface = UIColor.label.resolvedColor(with: traitCollection).withAlphaComponent(0.92)
        let text = UIColor.systemBackground.resolvedColor(with: traitCollection)
        backgroundColor = surface
        messageLabel.textColor = text
        actionButton?.tintColor = UIColor.tintColor.resolvedColor(with: traitCollection)
        var trailing = bounds.width - 2
        if let closeButton {
            let size = APSKToastMetrics.closeHitSize
            closeButton.frame = CGRect(x: trailing - size, y: (bounds.height - size) / 2, width: size, height: size)
            let icon = APSKToastMetrics.closeIconSize
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            closeIcon.bounds = CGRect(x: 0, y: 0, width: icon, height: icon)
            closeIcon.position = CGPoint(x: size / 2, y: size / 2)
            closeIcon.tintColor = text.cgColor
            closeIcon.accentColor = text.cgColor
            CATransaction.commit()
            trailing -= size
        }
        if let actionButton {
            let size = actionButton.intrinsicContentSize
            actionButton.frame = CGRect(x: trailing - size.width - 4, y: (bounds.height - size.height) / 2,
                                        width: size.width, height: size.height)
            trailing -= size.width + 12
        }
        let pad = APSKToastMetrics.padding
        messageLabel.frame = CGRect(x: pad, y: 0, width: max(trailing - pad, 0), height: bounds.height)
    }

    /// A hide from outside (the renderer's `hidden`) is remembered, so the
    /// toast's own show and hide never undo it. An un-hide from outside only
    /// lifts that hide: a toast that was never presented stays hidden until
    /// `present()`, so it never appears at rest without its entrance and
    /// countdown.
    override var isHidden: Bool {
        didSet {
            guard !isChangingVisibility else { return }
            isHiddenByHost = isHidden
            setVisible(isShown || isPresentPending)
        }
    }

    private func setVisible(_ visible: Bool) {
        isChangingVisibility = true
        isHidden = !visible || isHiddenByHost
        isChangingVisibility = false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil && isPresentPending {
            isPresentPending = false
            present()
        }
    }

    /// VoiceOver moved its focus; the toast pauses while it sits on the
    /// message or a button inside.
    @objc func accessibilityFocusMoved(_ notification: Notification) {
        let element = notification.userInfo?[UIAccessibility.focusedElementUserInfoKey] as AnyObject?
        focus.assistiveFocusMoved(to: element, container: self, parent: APSKUIKitToastView.accessibilityParent)
    }

    /// The view or accessibility container that holds `element`.
    static func accessibilityParent(_ element: AnyObject) -> AnyObject? {
        if let view = element as? UIView { return view.superview }
        if let item = element as? UIAccessibilityElement { return item.accessibilityContainer as AnyObject? }
        return nil
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        focus.keyboardFocusMoved(inside: context.nextFocusedView?.isDescendant(of: self) ?? false)
    }

    func present() {
        guard !isShown || isLeaving else { return }
        guard window != nil else {
            // Takes its place in the layout now (a hidden view in a stack view
            // is detached, and attaching it later costs a layout pass), drawn
            // clear until it comes in from the window.
            isPresentPending = true
            setVisible(true)
            layer.opacity = 0
            return
        }
        isShown = true
        isLeaving = false
        setVisible(true)
        announce()
        layer.removeAllAnimations()
        let motion = APSKOverlayMotion.toastEnter(reduceMotion: isReduceMotionOn)
        lastMotion = motion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 1
        layer.add(motion.animation(keyPath: "opacity", from: 0, to: 1), forKey: "apsk.toast.opacity")
        if motion.moves {
            let rise = motion.animation(keyPath: "position.y", from: APSKToastMetrics.rise, to: 0)
            rise.isAdditive = true
            layer.add(rise, forKey: "apsk.toast.rise")
        }
        CATransaction.commit()
        countdown?.start()
    }

    /// Asks VoiceOver to read the message (a toast appearing is not a focus
    /// change, so it would otherwise go unread).
    private func announce() {
        guard !isHiddenByHost, let message = messageLabel.text else { return }
        lastAnnouncement = message
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    @objc func closeTapped() { leave(.close) }
    @objc func actionTapped() { leave(.action) }

    func leave(_ reason: APSKToastExit) {
        if isPresentPending {
            isPresentPending = false
            setVisible(false)
        }
        guard isShown, !isLeaving else { return }
        isLeaving = true
        countdown?.cancel()
        let motion = APSKOverlayMotion.toastExit(reduceMotion: isReduceMotionOn)
        lastMotion = motion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in self?.finishLeaving(reason) }
        layer.opacity = 0
        layer.add(motion.animation(keyPath: "opacity", from: 1, to: 0), forKey: "apsk.toast.opacity")
        CATransaction.commit()
    }

    private func finishLeaving(_ reason: APSKToastExit) {
        guard isLeaving else { return }
        isLeaving = false
        isShown = false
        setVisible(false)
        if reason == .close { CallbackBridge.fire(token: closeToken, value: 0) }
        if reason == .action { CallbackBridge.fire(token: actionToken, value: 0) }
        CallbackBridge.fire(token: dismissToken, value: Double(reason.rawValue))
    }
}

private extension UIFont {
    func withSemibold() -> UIFont { UIFont.systemFont(ofSize: pointSize, weight: .semibold) }
}

@_cdecl("apsk_make_toast")
public func apskMakeToast(
    _ cMessage: UnsafePointer<CChar>?,
    _ cActionLabel: UnsafePointer<CChar>?,
    _ cCloseLabel: UnsafePointer<CChar>?,
    _ dismissAfter: Double,
    _ pausesOnHover: Int32,
    _ isPresented: Int32,
    _ closeToken: UInt64,
    _ actionToken: UInt64,
    _ dismissToken: UInt64
) -> UnsafeMutableRawPointer {
    let view = APSKUIKitToastView(
        message: cMessage.map { String(cString: $0) } ?? "",
        actionLabel: cActionLabel.map { String(cString: $0) },
        closeLabel: cCloseLabel.map { String(cString: $0) },
        dismissAfter: dismissAfter, closeToken: closeToken, actionToken: actionToken, dismissToken: dismissToken)
    if isPresented != 0 { view.present() }
    return Unmanaged.passRetained(view).toOpaque()
}

/// Presents the toast again. Returns an `APSKDriveStatus` (see the AppKit twin).
@_cdecl("apsk_toast_present")
public func apskToastPresent(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    guard let toast = Unmanaged<UIView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKUIKitToastView else {
        return APSKDriveStatus.wrongView.rawValue
    }
    let wasUp = toast.isUp
    toast.present()
    return APSKDriveStatus.of(changed: !wasUp && toast.isUp).rawValue
}

/// Leaves the toast as the person would. Returns an `APSKDriveStatus` (see
/// the AppKit twin).
@_cdecl("apsk_toast_leave")
public func apskToastLeave(_ viewPointer: UnsafeMutableRawPointer, _ reason: Int32) -> Int32 {
    guard let toast = Unmanaged<UIView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKUIKitToastView else {
        return APSKDriveStatus.wrongView.rawValue
    }
    let wasUp = toast.isUp
    toast.leave(APSKToastExit(rawValue: reason) ?? .close)
    return APSKDriveStatus.of(changed: wasUp && !toast.isUp).rawValue
}

// MARK: - Share button

/// `UI::ShareButton` on iOS: a button with the shipped `share` icon that
/// presents `UIActivityViewController` from itself (the popover source is
/// the button on iPad). A completed share shows `shared_label` for
/// `hold-success`; a canceled sheet stays at rest.
final class APSKUIKitShareButton: UIButton {
    let icon = APSKIconLayer(iconName: .share)
    let restLabel: String
    let sharedLabel: String
    let items: [Any]
    private(set) var phase: APSKSharePhase = .rest
    private var restWork: DispatchWorkItem?

    init(label: String, sharedLabel: String, items: [Any]) {
        self.restLabel = label
        self.sharedLabel = sharedLabel
        self.items = items
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.gray()
        configuration.title = label
        configuration.imagePadding = 6
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 34, bottom: 8, trailing: 14)
        self.configuration = configuration
        layer.addSublayer(icon)
        addTarget(self, action: #selector(share), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        icon.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        icon.position = CGPoint(x: 22, y: bounds.midY)
        icon.tintColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
        icon.accentColor = UIColor.tintColor.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    @objc func share() {
        guard let presenter = window?.rootViewController else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = self
        sheet.popoverPresentationController?.sourceRect = bounds
        sheet.completionWithItemsHandler = { [weak self] _, completed, _, _ in
            if completed { self?.showShared() }
        }
        (presenter.presentedViewController ?? presenter).present(sheet, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    func showShared() {
        restWork?.cancel()
        setPhase(.shared)
        let work = DispatchWorkItem { [weak self] in self?.setPhase(.rest) }
        restWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + APSKSharePhase.successHold, execute: work)
    }

    private func setPhase(_ next: APSKSharePhase) {
        guard next != phase else { return }
        phase = next
        configuration?.title = next == .shared ? sharedLabel : restLabel
    }
}

/// The shared link with the title the share sheet shows above it.
final class APSKUIKitShareLinkItem: NSObject, UIActivityItemSource {
    let link: Any
    let title: String

    init(link: Any, title: String) {
        self.link = link
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any { link }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { link }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                subjectForActivityType activityType: UIActivity.ActivityType?) -> String { title }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        if let url = link as? URL { metadata.originalURL = url; metadata.url = url }
        return metadata
    }
}

/// The items the share sheet shares: the link as a URL when it parses (else
/// as text), carrying `title` when one is given, and `text` beside it.
func apskShareItems(address: String, title: String?, text: String?) -> [Any] {
    let link: Any = URL(string: address).map { $0 as Any } ?? address as Any
    var items: [Any] = []
    if let title, !title.isEmpty {
        items.append(APSKUIKitShareLinkItem(link: link, title: title))
    } else {
        items.append(link)
    }
    if let text { items.append(text) }
    return items
}

@_cdecl("apsk_make_share_button")
public func apskMakeShareButton(
    _ cLabel: UnsafePointer<CChar>?,
    _ cSharedLabel: UnsafePointer<CChar>?,
    _ cURL: UnsafePointer<CChar>?,
    _ cTitle: UnsafePointer<CChar>?,
    _ cText: UnsafePointer<CChar>?
) -> UnsafeMutableRawPointer {
    let items = apskShareItems(address: cURL.map { String(cString: $0) } ?? "",
                               title: cTitle.map { String(cString: $0) },
                               text: cText.map { String(cString: $0) })
    let button = APSKUIKitShareButton(label: cLabel.map { String(cString: $0) } ?? "Share",
                                      sharedLabel: cSharedLabel.map { String(cString: $0) } ?? "Shared", items: items)
    return Unmanaged.passRetained(button).toOpaque()
}

@_cdecl("apsk_share_button_show_shared")
public func apskShareButtonShowShared(_ viewPointer: UnsafeMutableRawPointer) {
    (Unmanaged<UIView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKUIKitShareButton)?.showShared()
}

// MARK: - Popover trigger

/// A `UI::Popover` with a `trigger_label` on iOS: a button that presents
/// the content as a popover anchored to itself (a sheet on iPhone compact
/// widths, as UIKit adapts it).
final class APSKUIKitPopoverTrigger: UIButton, UIPopoverPresentationControllerDelegate {
    let content: UIView?
    let arrowDirection: UIPopoverArrowDirection
    let size: CGSize?
    let dismissToken: UInt64

    init(label: String, content: UIView?, arrowDirection: UIPopoverArrowDirection, size: CGSize?, dismissToken: UInt64) {
        self.content = content
        self.arrowDirection = arrowDirection
        self.size = size
        self.dismissToken = dismissToken
        super.init(frame: .zero)
        configuration = .gray()
        configuration?.title = label
        addTarget(self, action: #selector(show), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc func show() {
        guard let presenter = window?.rootViewController else { return }
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        if let content {
            content.translatesAutoresizingMaskIntoConstraints = false
            controller.view.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: controller.view.layoutMarginsGuide.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: controller.view.layoutMarginsGuide.trailingAnchor),
                content.topAnchor.constraint(equalTo: controller.view.layoutMarginsGuide.topAnchor),
            ])
        }
        controller.modalPresentationStyle = .popover
        controller.preferredContentSize = size ?? CGSize(width: 280, height: max(content?.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height ?? 80, 80) + 32)
        controller.popoverPresentationController?.sourceView = self
        controller.popoverPresentationController?.sourceRect = bounds
        controller.popoverPresentationController?.permittedArrowDirections =
            apskUIKitArrowDirection(arrowDirection, rightToLeft: effectiveUserInterfaceLayoutDirection == .rightToLeft)
        controller.popoverPresentationController?.delegate = self
        presenter.present(controller, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle {
        .none
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        CallbackBridge.fire(token: dismissToken, value: 0)
    }
}

/// Maps `UI::Popover#arrow_edge` to the arrow UIKit draws, through
/// `APSKPopoverSide` (shared with macOS and the web). The arrow sits on the
/// popover's edge that faces the trigger and points at it: `.up` opens the
/// popover below the trigger, `.left` opens it to the right (the trailing
/// side in left-to-right).
func apskUIKitArrowDirection(_ raw: Int32) -> UIPopoverArrowDirection {
    switch APSKPopoverSide.opening(forArrowEdge: raw).arrowPointing {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    }
}

/// The arrow for the trigger's layout direction: leading and trailing are
/// logical (as on the web), so `.left` and `.right` swap in right-to-left.
func apskUIKitArrowDirection(_ direction: UIPopoverArrowDirection, rightToLeft: Bool) -> UIPopoverArrowDirection {
    guard rightToLeft else { return direction }
    if direction == .left { return .right }
    if direction == .right { return .left }
    return direction
}

@_cdecl("apsk_make_popover_trigger")
public func apskMakePopoverTrigger(
    _ cLabel: UnsafePointer<CChar>?,
    _ contentPointer: UnsafeMutableRawPointer?,
    _ arrowEdge: Int32,
    _ width: Double,
    _ height: Double,
    _ dismissToken: UInt64
) -> UnsafeMutableRawPointer {
    let content = contentPointer.map { Unmanaged<UIView>.fromOpaque($0).takeUnretainedValue() }
    let direction = apskUIKitArrowDirection(arrowEdge)
    let size = width > 0 && height > 0 ? CGSize(width: width, height: height) : nil
    let trigger = APSKUIKitPopoverTrigger(label: cLabel.map { String(cString: $0) } ?? "", content: content,
                                          arrowDirection: direction, size: size, dismissToken: dismissToken)
    return Unmanaged.passRetained(trigger).toOpaque()
}

// MARK: - Tooltip

/// Adds a `UIToolTipInteraction` with `text` to the view (pointer hover on
/// iPad and Mac Catalyst; long press shows nothing extra on iPhone).
@_cdecl("apsk_uikit_add_tooltip")
public func apskUIKitAddTooltip(_ viewPointer: UnsafeMutableRawPointer, _ cText: UnsafePointer<CChar>?) {
    let view = Unmanaged<UIView>.fromOpaque(viewPointer).takeUnretainedValue()
    guard let cText else { return }
    if #available(iOS 15.0, *) {
        view.addInteraction(UIToolTipInteraction(defaultToolTip: String(cString: cText)))
    }
}
#endif
