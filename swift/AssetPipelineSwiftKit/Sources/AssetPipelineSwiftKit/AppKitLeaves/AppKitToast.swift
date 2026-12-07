// AppKitToast — `UI::Snackbar` as an AppKit toast (wave C6a, catalog
// "toast close button and exit motion", plan phase 5 "toast with timeout
// and action").
//
// An inverse surface with continuous corners holds the message, the
// optional action button and an X close button drawn from the shipped
// `close` icon with a 44-point hit area. The toast comes in on
// `spring-snappy` (opacity plus an 8-point rise) and leaves on `ease-in`
// over `duration-fast`, then rests in its stack slot and fires its tokens:
// close (X only), action (action only) and dismiss (every exit). At rest
// after an exit the toast stays an arranged subview, clear, its slot
// collapsed to zero and its share of the stack's spacing taken out (the
// next display cycle lays both out, and the neighbors sit where they sat
// before it came in), and its tokens fire on the next main-queue turn:
// hiding a view in an NSStackView detaches it and forces a layout pass,
// and work that lands at the end of the exit holds a click queued behind
// it until the next frame (lane row effect_80_toast_close). The exit ends
// on a main-queue turn of its own when the motion ends (Core Animation's
// completion can arrive 60 to 75 ms later, about when the next click
// does), and the slot collapses on a turn with no click or key press in
// the last frame (one the app dispatched or one waiting in its queue,
// posted ones included), so the layout the collapse causes (the
// whole list below the toast moves) shares no run-loop turn with a press
// (unless presses keep coming for 0.5 s, when it collapses anyway). It closes
// itself after `dismiss_after` with one scheduled work item per countdown
// (`APSKToastCountdown`); the countdown pauses while the pointer is inside
// (one `NSTrackingArea` made at mount) or keyboard focus is inside, and
// resumes with the time that was left. VoiceOver on macOS tells the app
// nothing when its cursor lands on the message, so while VoiceOver runs the
// countdown holds and the toast stays until the person closes it or acts;
// with VoiceOver's default "keyboard focus follows the cursor", the cursor
// on a button is keyboard focus as well. Under Reduce Motion both moves are
// a 100 ms cross-fade. Escape leaves as the X does. A presented toast waits
// until it is in a window before it comes in, then announces its message.

#if os(macOS)
import AppKit
import Foundation

/// A button that reports keyboard focus coming and going (the toast pauses
/// its countdown while focus sits on any of its buttons).
class APSKFocusReportingButton: NSButton {
    var onFocusChange: ((Bool) -> Void)?
    private(set) var hasKeyboardFocus = false
    /// The toast left and rests clear in its slot: the button takes no
    /// keyboard focus until the toast is presented again.
    var isParked = false

    override var acceptsFirstResponder: Bool { isParked ? false : super.acceptsFirstResponder }
    override var canBecomeKeyView: Bool { isParked ? false : super.canBecomeKeyView }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { setKeyboardFocus(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { setKeyboardFocus(false) }
        return accepted
    }

    private func setKeyboardFocus(_ focused: Bool) {
        hasKeyboardFocus = focused
        onFocusChange?(focused)
        keyboardFocusDidChange()
    }

    /// Subclasses redraw their focused look here.
    func keyboardFocusDidChange() {}
}

/// The X close button: the shipped `close` icon in a 44-point hit area.
final class APSKToastCloseButton: APSKFocusReportingButton {
    let icon = APSKIconLayer(iconName: .close)
    /// The soft circle behind the X while hovered or focused: smaller than
    /// the 44-point hit area, so it sits inside the toast with room around it.
    let hoverCircle = CALayer()
    private var tracking: NSTrackingArea?
    private(set) var isHovered = false { didSet { showHover() } }

    init(label: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: APSKToastMetrics.closeHitSize, height: APSKToastMetrics.closeHitSize))
        isBordered = false
        title = ""
        imagePosition = .noImage
        wantsLayer = true
        hoverCircle.cornerRadius = APSKToastMetrics.closeHoverSize / 2
        layer?.addSublayer(hoverCircle)
        layer?.addSublayer(icon)
        translatesAutoresizingMaskIntoConstraints = true
        setAccessibilityLabel(label)
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let size = APSKToastMetrics.closeIconSize
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        icon.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        icon.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let circle = APSKToastMetrics.closeHoverSize
        hoverCircle.bounds = CGRect(x: 0, y: 0, width: circle, height: circle)
        hoverCircle.position = icon.position
        CATransaction.commit()
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func keyboardFocusDidChange() { showHover() }

    /// The hovered or focused look: a soft circle behind the X.
    func showHover(forced: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hoverCircle.backgroundColor = (forced || isHovered || hasKeyboardFocus) ? CGColor(gray: 0.5, alpha: 0.28) : nil
        CATransaction.commit()
    }

    func applyColors(_ color: CGColor) {
        icon.tintColor = color
        icon.accentColor = color
    }
}

/// The app's own record of clicks and key presses (the down events), on
/// the monotonic clock, whether the hardware sent them or the app posted
/// them to itself (`NSApp.postEvent`, which `CGEventSource` never counts):
/// when the app last dispatched one (one local event monitor for the app,
/// made when the first toast comes in), and whether one waits in the app's
/// event queue now. Presses that nested tracking loops take (menus, control
/// tracking, window drags) never reach the monitor. Main thread only.
enum APSKAppPressClock {
    private static var monitor: Any?
    private static var lastPressUptime: TimeInterval?
    /// A run-loop mode no source, timer or observer is added to: the peek
    /// below runs the main run loop in it, so nothing but AppKit's own event
    /// fetch can run there (no Core Animation commit, no display cycle, no
    /// main-queue block).
    private static let peekMode = RunLoop.Mode("APSKAppPressClockPeek")
    private static let pressEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]

    static var isWatching: Bool { monitor != nil }

    static func startWatching() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: pressEvents) { event in
            notePress(at: ProcessInfo.processInfo.systemUptime)
            return event
        }
    }

    /// Records a press dispatched at `uptime`. Internal for tests.
    static func notePress(at uptime: TimeInterval) {
        lastPressUptime = uptime
    }

    /// Seconds from the last press this app dispatched to `now` (never
    /// below 0); infinite before the first.
    static func secondsSinceLastPress(now: TimeInterval) -> TimeInterval {
        guard let lastPressUptime else { return .infinity }
        return max(now - lastPressUptime, 0)
    }

    /// Whether a click or key press waits in the app's event queue now,
    /// left there (a non-blocking look, with no dequeue). It sees a press
    /// posted before this call; one posted later in the same turn it cannot.
    static func isPressWaiting() -> Bool {
        NSApp.nextEvent(matching: pressEvents, until: .distantPast, inMode: peekMode, dequeue: false) != nil
    }

    /// Forgets the last press. Internal for tests.
    static func reset() {
        lastPressUptime = nil
    }
}

/// The toast view.
final class APSKAppKitToastView: NSView {
    let messageField: NSTextField
    let actionButton: APSKFocusReportingButton?
    let closeButton: APSKToastCloseButton?
    let closeToken: UInt64
    let actionToken: UInt64
    let dismissToken: UInt64
    private(set) var countdown: APSKToastCountdown?
    /// Keyboard focus on the action or the X pauses the countdown.
    private(set) lazy var focus = APSKToastFocus { [weak self] inside in self?.countdown?.setFocusInside(inside) }
    private var pointerArea: NSTrackingArea?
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
    /// The toast left: it keeps its stack slot, collapsed once a quiet turn
    /// comes (`isSlotCollapsed`), and its layer is clear, so presenting again
    /// re-attaches nothing. It takes no clicks, keyboard focus or
    /// accessibility focus while parked.
    private(set) var isParked = false
    /// Collapse a parked toast's slot to zero. Along the stack's orientation
    /// (height in a vertical stack, width in a horizontal one) the collapse
    /// is required; across it, it sits just below required, so the toast's
    /// own breadth no longer sizes the stack and a stack that fills its
    /// views across still wins. Made on the first exit.
    private(set) var parkedSize: (height: NSLayoutConstraint, width: NSLayoutConstraint)?
    /// The toast's own constant width and height equalities that the park
    /// switched off: the renderer's size pins (`objc_constrain_width` and
    /// `objc_constrain_height`, at 999) would otherwise tie with the
    /// cross-axis collapse and keep part of the toast's breadth in the
    /// stack. `unpark()` switches them back on.
    private(set) var parkedPins: [NSLayoutConstraint] = []
    /// The stack the toast parked in, so unparking recomputes its spacing
    /// even if the toast left it meanwhile.
    private weak var parkedStack: NSStackView?
    /// The parked toast's slot is collapsed (it waits for a quiet turn after
    /// the park; `APSKToastStackSpacing` takes the spacing out only then).
    private(set) var isSlotCollapsed = false
    /// The collapse waiting for a turn with no recent press, and the clock
    /// time after which it runs anyway.
    private var pendingCollapse: DispatchWorkItem?
    private var collapseDeadline: TimeInterval = 0
    /// The end of the exit, scheduled for the end of the exit motion.
    private var pendingExitEnd: DispatchWorkItem?
    /// Counts exits, so the end of an earlier exit (its transaction's
    /// completion) never ends a later one.
    private var exitNumber: UInt64 = 0
    /// How long a collapse waits for a quiet turn before it runs anyway.
    static let collapseWaitLimit: TimeInterval = 0.5
    /// One frame: a press this recent may still wait in the event queue, so
    /// a collapse now could share its run-loop turn.
    static let quietInputAge: TimeInterval = 1.0 / 60
    /// A wait shorter than this runs now: it is below the main queue's
    /// timer precision, and a clock sum can leave a rounding step of a
    /// frame that would otherwise re-arm without end on a clock that stands
    /// still.
    static let shortestWait: TimeInterval = 0.001
    /// Set by tests: replaces the seconds since the last click or key press
    /// (`lastInputAge()`, both sources).
    var lastInputAgeOverride: (() -> TimeInterval)?
    /// Whether a click or key press waits in the app's event queue now;
    /// tests replace it.
    var pressWaiting: () -> Bool = { APSKAppPressClock.isPressWaiting() }
    /// Seconds since the last click or key press in this login session;
    /// tests replace it to read the app's own presses alone.
    var sessionPressAge: () -> TimeInterval = {
        let presses: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        return presses.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? .infinity
    }
    /// The monotonic clock and the main-queue scheduler the exit end and the
    /// collapse use; tests pass their own (as `APSKToastCountdown` takes).
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var schedule: (TimeInterval, DispatchWorkItem) -> Void = { delay, item in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
    /// Set by tests: replaces the platform Reduce Motion read.
    var reduceMotionOverride: Bool?
    /// Set by tests: replaces the platform VoiceOver read.
    var voiceOverOverride: Bool? { didSet { syncVoiceOver() } }
    private var voiceOverObservation: NSKeyValueObservation?
    private(set) var lastMotion: APSKOverlayMotion?
    /// Called after the exit motion with the reason (tests, specs).
    var onExit: ((APSKToastExit) -> Void)?

    init(message: String, actionLabel: String?, closeLabel: String?, dismissAfter: TimeInterval,
         pausesOnHover: Bool, closeToken: UInt64, actionToken: UInt64, dismissToken: UInt64) {
        messageField = NSTextField(labelWithString: message)
        actionButton = actionLabel.map(APSKAppKitToastView.makeActionButton)
        closeButton = closeLabel.map { APSKToastCloseButton(label: $0) }
        self.closeToken = closeToken
        self.actionToken = actionToken
        self.dismissToken = dismissToken
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = APSKToastMetrics.cornerRadius
        layer?.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false
        messageField.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        messageField.translatesAutoresizingMaskIntoConstraints = true
        addSubview(messageField)
        if let actionButton {
            actionButton.target = self
            actionButton.action = #selector(actionClicked)
            actionButton.onFocusChange = { [weak self] inside in self?.focus.keyboardFocusMoved(inside: inside) }
            actionButton.translatesAutoresizingMaskIntoConstraints = true
            addSubview(actionButton)
        }
        if let closeButton {
            closeButton.target = self
            closeButton.action = #selector(closeClicked)
            closeButton.onFocusChange = { [weak self] inside in self?.focus.keyboardFocusMoved(inside: inside) }
            addSubview(closeButton)
        }
        if dismissAfter > 0 {
            countdown = APSKToastCountdown(total: dismissAfter) { [weak self] in self?.leave(.timeout) }
        }
        if pausesOnHover {
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            pointerArea = area
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(message)
        setVisible(false)
        voiceOverObservation = NSWorkspace.shared.observe(\.isVoiceOverEnabled, options: []) { [weak self] _, _ in
            DispatchQueue.main.async { self?.syncVoiceOver() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The action button: borderless, its title in the semibold system font.
    /// Built with `init(frame:)` and made borderless before it gets a title:
    /// `init(title:target:action:)` sizes a bordered push button first,
    /// which on macOS 26 asks the SwiftUI bezel (about 1 ms per toast, most
    /// of the toast's build; C6a-evidence/mount-cost).
    private static func makeActionButton(_ title: String) -> APSKFocusReportingButton {
        let button = APSKFocusReportingButton(frame: .zero)
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        // One line, cut with an ellipsis when the toast is narrow.
        button.lineBreakMode = .byTruncatingTail
        button.cell?.wraps = false
        button.title = title
        return button
    }

    override var isFlipped: Bool { true }

    /// A hide from outside (the renderer's `hidden`) is remembered, so the
    /// toast's own show and hide never undo it. An un-hide from outside only
    /// lifts that hide: a toast that was never presented stays hidden until
    /// `present()`, so it never appears at rest without its entrance and
    /// countdown.
    override var isHidden: Bool {
        didSet {
            guard !isChangingVisibility else { return }
            isHiddenByHost = isHidden
            setVisible(isShown || isPresentPending || isParked)
        }
    }

    private func setVisible(_ visible: Bool) {
        isChangingVisibility = true
        isHidden = !visible || isHiddenByHost
        isChangingVisibility = false
    }

    /// Parks the toast after its exit: the layer is already clear, and from
    /// now on it takes no clicks, keyboard focus or accessibility focus
    /// (keyboard focus leaves its buttons). Its stack slot collapses through
    /// a constraint and its spacing through the stack's custom spacing
    /// (`APSKToastStackSpacing`, one per stack, so any number of parked
    /// toasts compose), with no layout pass now (the stack is laid out on
    /// the next display cycle). The collapse moves every view after the
    /// toast, so it runs on a turn with no click or key press in the last
    /// frame (`collapseSlotOnAQuietTurn`). Only a stack view's arranged
    /// toast collapses: a toast placed by frame has no constraints to give
    /// its size back when it returns, so it keeps its frame, clear.
    /// Internal so window-free tests can park a toast without its exit.
    func park() {
        isParked = true
        actionButton?.isParked = true
        closeButton?.isParked = true
        if let window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: self) {
            window.makeFirstResponder(nil)
        }
        collapseDeadline = clock() + Self.collapseWaitLimit
        collapseSlotOnAQuietTurn()
    }

    /// Collapses the slot now when no click or key press came in the last
    /// frame (or the toast is in no window, so no click can wait on it, or
    /// `collapseDeadline` passed). Otherwise it waits once, until the last
    /// press is a frame old: a newer press arms it again, so it wakes per
    /// press, not per frame.
    private func collapseSlotOnAQuietTurn() {
        pendingCollapse?.cancel()
        pendingCollapse = nil
        guard isParked, !isSlotCollapsed,
              let stack = superview as? NSStackView, stack.arrangedSubviews.contains(self) else { return }
        let age = window == nil ? .infinity : lastInputAge()
        let wait = min(Self.quietInputAge - age, collapseDeadline - clock())
        guard wait >= Self.shortestWait else {
            collapseSlot(in: stack)
            return
        }
        let retry = DispatchWorkItem { [weak self] in self?.collapseSlotOnAQuietTurn() }
        pendingCollapse = retry
        schedule(wait, retry)
    }

    /// Seconds since the last click or key press (the down events: an up
    /// comes right after its down). A press waiting in the app's event queue
    /// now (`pressWaiting`, posted ones included) is 0 s old. Otherwise the
    /// newer of the last press this app dispatched (`APSKAppPressClock`,
    /// posted ones included) and the last one in this login session
    /// (`CGEventSource`: hardware presses only).
    private func lastInputAge() -> TimeInterval {
        if let lastInputAgeOverride { return lastInputAgeOverride() }
        if pressWaiting() { return 0 }
        return min(APSKAppPressClock.secondsSinceLastPress(now: clock()), sessionPressAge())
    }

    /// A parked toast arranged in a stack again while its collapse waited
    /// (or after the wait was dropped) collapses there at once: the host is
    /// laying the stack out already, and a clear slot there would show.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        guard isParked && !isSlotCollapsed else { return }
        collapseDeadline = clock()
        collapseSlotOnAQuietTurn()
    }

    /// Gives a parked toast its slot and spacing back; `present()` brings its
    /// opacity. Internal for the same tests.
    func unpark() {
        guard isParked else { return }
        isParked = false
        pendingCollapse?.cancel()
        pendingCollapse = nil
        actionButton?.isParked = false
        closeButton?.isParked = false
        guard isSlotCollapsed else { return }
        isSlotCollapsed = false
        parkedSize?.height.isActive = false
        parkedSize?.width.isActive = false
        NSLayoutConstraint.activate(parkedPins)
        parkedPins = []
        if let stack = parkedStack {
            parkedStack = nil
            APSKToastStackSpacing.update(stack)
        }
    }

    /// Takes the parked toast's slot out of its stack as a hidden (detached)
    /// view's would be: zero size, and no spacing on either side (the
    /// stack's `APSKToastStackSpacing` works out the spacing for every
    /// parked toast in it at once).
    private func collapseSlot(in stack: NSStackView) {
        let size = parkedSize ?? (heightAnchor.constraint(equalToConstant: 0), widthAnchor.constraint(equalToConstant: 0))
        parkedSize = size
        let vertical = stack.orientation == .vertical
        size.height.priority = vertical ? .required : NSLayoutConstraint.Priority(999)
        size.width.priority = vertical ? NSLayoutConstraint.Priority(999) : .required
        // The toast's own size pins (a constant equality on its width or
        // height, no second item) step aside while it is parked.
        parkedPins = constraints.filter { pin in
            pin.isActive && pin !== size.height && pin !== size.width && pin.firstItem === self
                && pin.secondItem == nil && pin.relation == .equal
                && (pin.firstAttribute == .width || pin.firstAttribute == .height)
        }
        NSLayoutConstraint.deactivate(parkedPins)
        size.height.isActive = true
        size.width.isActive = true
        isSlotCollapsed = true
        parkedStack = stack
        APSKToastStackSpacing.update(stack)
    }

    /// A parked toast is clear (and its slot collapses): clicks pass through it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        isParked ? nil : super.hitTest(point)
    }

    override func isAccessibilityElement() -> Bool {
        isParked ? false : super.isAccessibilityElement()
    }

    override func accessibilityChildren() -> [Any]? {
        isParked ? [] : super.accessibilityChildren()
    }

    private var isReduceMotionOn: Bool {
        reduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// While VoiceOver runs, the countdown holds (see the header comment).
    func syncVoiceOver() {
        focus.screenReaderRunning(voiceOverOverride ?? NSWorkspace.shared.isVoiceOverEnabled)
    }

    override var intrinsicContentSize: NSSize {
        let message = messageField.intrinsicContentSize
        let action = actionButton?.intrinsicContentSize ?? .zero
        let close: CGFloat = closeButton == nil ? 0 : APSKToastMetrics.closeHitSize
        let width = APSKToastMetrics.padding * 2 + message.width + (action.width > 0 ? action.width + 12 : 0) + close
        return NSSize(width: max(width, 280), height: APSKToastMetrics.minHeight)
    }

    override func layout() {
        super.layout()
        let pad = APSKToastMetrics.padding
        var trailing = bounds.width - 4
        if let closeButton {
            let size = APSKToastMetrics.closeHitSize
            closeButton.frame = NSRect(x: trailing - size, y: (bounds.height - size) / 2, width: size, height: size)
            trailing -= size
        }
        if let actionButton {
            let size = actionButton.intrinsicContentSize
            actionButton.frame = NSRect(x: trailing - size.width - 4, y: (bounds.height - size.height) / 2,
                                        width: size.width, height: size.height)
            trailing -= size.width + 12
        }
        let message = messageField.intrinsicContentSize
        messageField.frame = NSRect(x: pad, y: (bounds.height - message.height) / 2,
                                    width: max(trailing - pad, 0), height: message.height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyColors()
        if window != nil && isPresentPending {
            isPresentPending = false
            present()
        }
    }

    /// The inverse surface: the label color as the fill, the window
    /// background as the text, so the toast reads dark in light mode and
    /// light in dark mode.
    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let surface = NSColor.labelColor.withAlphaComponent(0.92)
            let text = NSColor.windowBackgroundColor
            layer?.backgroundColor = surface.cgColor
            messageField.textColor = text
            if let actionButton {
                actionButton.contentTintColor = NSColor.controlAccentColor.blended(withFraction: 0.35, of: text)
                actionButton.attributedTitle = NSAttributedString(string: actionButton.title, attributes: [
                    .foregroundColor: actionButton.contentTintColor ?? text,
                    .font: actionButton.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
                ])
            }
            closeButton?.applyColors(text.cgColor)
        }
    }

    override func mouseEntered(with event: NSEvent) { countdown?.setPointerInside(true) }
    override func mouseExited(with event: NSEvent) { countdown?.setPointerInside(false) }

    /// Escape with focus in the toast leaves it as the X does.
    override func cancelOperation(_ sender: Any?) { leave(.close) }

    /// Shows the toast, announces its message and starts its countdown;
    /// waits until the toast is in a window first.
    func present() {
        guard !isShown || isLeaving else { return }
        if isLeaving {
            // The exit is over: neither its scheduled end nor its
            // transaction's completion ends it now.
            pendingExitEnd?.cancel()
            pendingExitEnd = nil
            exitNumber &+= 1
        }
        guard window != nil else {
            isShown = false
            isLeaving = false
            // Takes its place in the layout now (a hidden view in a stack view
            // is detached, and attaching it later costs a layout pass), drawn
            // clear until it comes in from the window.
            isPresentPending = true
            unpark()
            setVisible(true)
            layer?.opacity = 0
            return
        }
        isShown = true
        isLeaving = false
        APSKAppPressClock.startWatching()
        unpark()
        setVisible(true)
        announce()
        layer?.removeAllAnimations()
        let motion = APSKOverlayMotion.toastEnter(reduceMotion: isReduceMotionOn)
        lastMotion = motion
        guard let layer else { syncVoiceOver(); countdown?.start(); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 1
        layer.add(motion.animation(keyPath: "opacity", from: 0, to: 1), forKey: "apsk.toast.opacity")
        if motion.moves {
            // The rise: from 8 points lower on screen to rest.
            let rise = motion.animation(keyPath: "position.y", from: riseOffset, to: 0)
            rise.isAdditive = true
            layer.add(rise, forKey: "apsk.toast.rise")
        }
        CATransaction.commit()
        syncVoiceOver()
        countdown?.start()
    }

    /// Asks VoiceOver to read the message (a toast appearing is not a focus
    /// change, so it would otherwise go unread). Posted on the next main
    /// queue turn, so the request stays off the mount and the entrance.
    private func announce() {
        guard !isHiddenByHost else { return }
        let message = messageField.stringValue
        lastAnnouncement = message
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isShown, !self.isLeaving else { return }
            NSAccessibility.post(element: self.window ?? self, notification: .announcementRequested, userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
    }

    /// Lower on screen is +y in flipped layer geometry and -y otherwise.
    private var riseOffset: CGFloat {
        let flipped = superview?.isFlipped ?? false
        return flipped ? APSKToastMetrics.rise : -APSKToastMetrics.rise
    }

    @objc func closeClicked() { leave(.close) }
    @objc func actionClicked() { leave(.action) }

    /// Plays the exit motion, parks the toast and fires its tokens.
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
        exitNumber &+= 1
        let exit = exitNumber
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // A fallback: the scheduled end below normally comes first.
        CATransaction.setCompletionBlock { [weak self] in self?.endExit(exit, reason) }
        if let layer {
            layer.opacity = 0
            // The fade starts now, not when an enclosing transaction (the
            // click's) commits, so it ends with the scheduled end below.
            let fade = motion.animation(keyPath: "opacity", from: 1, to: 0)
            fade.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.add(fade, forKey: "apsk.toast.opacity")
        }
        CATransaction.commit()
        // The exit ends on a main-queue turn of its own when the motion ends,
        // not on Core Animation's completion, which can arrive 60 to 75 ms
        // later, about when the next click does.
        let end = DispatchWorkItem { [weak self] in self?.endExit(exit, reason) }
        pendingExitEnd = end
        schedule(motion.duration, end)
    }

    /// Ends exit number `exit` if it is still the toast's current exit.
    private func endExit(_ exit: UInt64, _ reason: APSKToastExit) {
        guard exit == exitNumber else { return }
        finishLeaving(reason)
    }

    /// The end of the exit, kept cheap so a click queued behind it is
    /// dispatched at once: the toast parks, and its tokens fire on the next
    /// main-queue turn (close or action first, then dismiss, once each).
    /// Internal so tests can end the exit at once; a second call is a no-op.
    func finishLeaving(_ reason: APSKToastExit) {
        guard isLeaving else { return }
        isLeaving = false
        isShown = false
        pendingExitEnd?.cancel()
        pendingExitEnd = nil
        park()
        let closeToken = closeToken, actionToken = actionToken, dismissToken = dismissToken
        DispatchQueue.main.async { [weak self] in
            if reason == .close { CallbackBridge.fire(token: closeToken, value: 0) }
            if reason == .action { CallbackBridge.fire(token: actionToken, value: 0) }
            CallbackBridge.fire(token: dismissToken, value: Double(reason.rawValue))
            self?.onExit?(reason)
        }
    }
}

/// The spacing of one stack view that holds parked toasts, kept on the
/// stack (an associated object) while any toast in it is parked. A stack
/// puts its spacing after each visible arranged view that has a visible
/// view after it, and a hidden view is detached and takes none. A parked
/// toast whose slot collapsed is laid out like that hidden view: the
/// spacing after it is 0, and so is the spacing after the last live view
/// when only parked toasts and hidden views follow it. Every park and
/// unpark recomputes the whole stack, so parked toasts in any number and
/// order compose. Each view's
/// own custom spacing is recorded the first time it is zeroed and goes
/// back when it no longer needs to be; with nothing left to give back, the
/// stack drops this object. Setting a custom spacing forces no layout pass.
/// A neighbor hidden or shown while a toast is parked is counted at the
/// next park or unpark in that stack, not at once.
final class APSKToastStackSpacing {
    private static var key: UInt8 = 0

    /// A zeroed view and the custom spacing the host gave it
    /// (`NSStackView.useDefaultSpacing` when none).
    private struct Zeroed {
        weak var view: NSView?
        let hostSpacing: CGFloat
    }

    private var zeroed: [ObjectIdentifier: Zeroed] = [:]

    /// Recomputes `stack`'s spacing from the state of its arranged views.
    static func update(_ stack: NSStackView) {
        let existing = objc_getAssociatedObject(stack, &key) as? APSKToastStackSpacing
        let spacing = existing ?? APSKToastStackSpacing()
        spacing.apply(to: stack)
        if spacing.zeroed.isEmpty {
            if existing != nil { objc_setAssociatedObject(stack, &key, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
        } else if existing == nil {
            objc_setAssociatedObject(stack, &key, spacing, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    private func apply(to stack: NSStackView) {
        let views = stack.arrangedSubviews
        let parked = views.map { ($0 as? APSKAppKitToastView)?.isSlotCollapsed ?? false }
        let gone = views.indices.map { parked[$0] || (stack.detachesHiddenViews && views[$0].isHidden) }
        var wanted = Set<ObjectIdentifier>()
        for index in views.indices where parked[index] {
            wanted.insert(ObjectIdentifier(views[index]))
        }
        // The last live view, when a parked toast comes after it and only
        // parked toasts or hidden views do.
        if let last = views.indices.last(where: { !gone[$0] }), parked[(last + 1)...].contains(true) {
            wanted.insert(ObjectIdentifier(views[last]))
        }

        // Give back every spacing that no longer needs to be 0.
        for (id, entry) in zeroed where !wanted.contains(id) {
            zeroed[id] = nil
            if let view = entry.view, views.contains(where: { $0 === view }) {
                stack.setCustomSpacing(entry.hostSpacing, after: view)
            }
        }
        for view in views where wanted.contains(ObjectIdentifier(view)) {
            let id = ObjectIdentifier(view)
            if zeroed[id]?.view !== view {
                zeroed[id] = Zeroed(view: view, hostSpacing: stack.customSpacing(after: view))
            }
            if stack.customSpacing(after: view) != 0 { stack.setCustomSpacing(0, after: view) }
        }
    }
}

/// Builds the toast. A NULL `actionLabel` shows no action button and a NULL
/// `closeLabel` no X. `dismissAfter` in seconds; 0 or less never times out.
/// Returns a +1 retained view; with `isPresented` 1 it comes in once it is
/// in a window.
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
    let view = APSKAppKitToastView(
        message: cMessage.map { String(cString: $0) } ?? "",
        actionLabel: cActionLabel.map { String(cString: $0) },
        closeLabel: cCloseLabel.map { String(cString: $0) },
        dismissAfter: dismissAfter, pausesOnHover: pausesOnHover != 0,
        closeToken: closeToken, actionToken: actionToken, dismissToken: dismissToken)
    if isPresented != 0 { view.present() }
    return Unmanaged.passRetained(view).toOpaque()
}

/// Presents the toast again (native specs, the scene, the lane). Returns an
/// `APSKDriveStatus`: 1 when the toast comes in (or waits for its window),
/// 0 when the view is not a toast, -1 when it was already shown.
@_cdecl("apsk_toast_present")
public func apskToastPresent(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    guard let toast = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKAppKitToastView else {
        return APSKDriveStatus.wrongView.rawValue
    }
    let wasUp = toast.isUp
    toast.present()
    return APSKDriveStatus.of(changed: !wasUp && toast.isUp).rawValue
}

/// Leaves the toast as the person would: 0 the X, 1 the action, 2 timeout.
/// Returns an `APSKDriveStatus`: 1 when the toast starts leaving, 0 when
/// the view is not a toast, -1 when it was not shown.
@_cdecl("apsk_toast_leave")
public func apskToastLeave(_ viewPointer: UnsafeMutableRawPointer, _ reason: Int32) -> Int32 {
    guard let toast = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKAppKitToastView else {
        return APSKDriveStatus.wrongView.rawValue
    }
    let wasUp = toast.isUp
    toast.leave(APSKToastExit(rawValue: reason) ?? .close)
    return APSKDriveStatus.of(changed: wasUp && !toast.isUp).rawValue
}

/// Shows the X's hovered look without a pointer (captures).
@_cdecl("apsk_toast_show_close_hover")
public func apskToastShowCloseHover(_ viewPointer: UnsafeMutableRawPointer) {
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKAppKitToastView
    view?.closeButton?.showHover(forced: true)
}
#endif
