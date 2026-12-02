// OverlaysTests — wave C6a: the accordion's one-open rule and motion, the
// toast's countdown, exits and callbacks, the share button's phases, the
// popover trigger's edge, the state cursor, and the source rule that the
// new files schedule no per-frame timer.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

/// Records every token the Swift side fires.
private var firedTokens: [(UInt64, Double)] = []
private let recordToken: @convention(c) (UInt64, Double) -> Void = { token, value in firedTokens.append((token, value)) }

final class OverlaysTests: XCTestCase {
    /// Windows the tests mount views in, closed in tearDown.
    private var windows: [NSWindow] = []

    override func setUp() {
        super.setUp()
        firedTokens = []
        APSKRuntime._installTestTrampoline(recordToken)
    }

    override func tearDown() {
        windows.forEach { $0.close() }
        windows = []
        super.tearDown()
    }

    /// A window off screen holding `view` (a toast comes in only once it is
    /// in a window).
    @discardableResult
    private func mount(_ view: NSView, width: CGFloat = 320, height: CGFloat = 48) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: width, height: height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        windows.append(window)
        return window
    }

    private func label(_ text: String) -> NSView {
        let field = NSTextField(labelWithString: text)
        return field
    }

    private func mountedAccordion(open: Int? = nil, reduceMotion: Bool = false) -> APSKAppKitAccordionView {
        let view = APSKAppKitAccordionView(titles: ["One", "Two", "Three"],
                                           contents: [label("A"), label("B"), label("C")],
                                           openIndex: open, openChangeToken: 41, toggleToken: 0)
        view.reduceMotionOverride = reduceMotion
        view.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
        view.layoutSubtreeIfNeeded()
        return view
    }

    // MARK: Accordion

    func testOneOpenRule() {
        XCTAssertEqual(APSKAccordionRule.openIndex(afterClickOn: 1, current: nil), 1)
        XCTAssertEqual(APSKAccordionRule.openIndex(afterClickOn: 2, current: 1), 2)
        XCTAssertNil(APSKAccordionRule.openIndex(afterClickOn: 1, current: 1))
    }

    func testClickOpensOneClosesOtherAndReports() {
        let view = mountedAccordion(open: 0)
        view.clickHeader(at: 2)
        XCTAssertEqual(view.openIndex, 2)
        XCTAssertEqual(view.clips[0].frame.height, 0)
        XCTAssertGreaterThan(view.clips[2].frame.height, 0)
        view.clickHeader(at: 2)
        XCTAssertNil(view.openIndex)
        XCTAssertEqual(firedTokens.map(\.1), [2, -1])
        XCTAssertTrue(firedTokens.allSatisfy { $0.0 == 41 })
    }

    func testHeadersReportExpandedState() {
        let view = mountedAccordion(open: 1)
        XCTAssertTrue(view.headers[1].isAccessibilityExpanded())
        XCTAssertFalse(view.headers[0].isAccessibilityExpanded())
        XCTAssertEqual(view.headers[1].accessibilityRole(), .button)
    }

    func testAccordionMotionUsesSpringSmoothAndRotatesChevron() {
        let view = mountedAccordion()
        view.clickHeader(at: 1)
        XCTAssertEqual(view.lastMotion, .spring(AssetPipelineMotion.springSmooth))
        let spin = view.headers[1].chevron.animation(forKey: "apsk.chevron") as? CASpringAnimation
        XCTAssertNotNil(spin)
        XCTAssertEqual(Double(spin?.stiffness ?? 0), AssetPipelineMotion.springSmooth.stiffness, accuracy: 0.001)
        XCTAssertEqual(Double(spin?.damping ?? 0), AssetPipelineMotion.springSmooth.damping, accuracy: 0.001)
        // A quarter turn, pointing down in the header's flipped geometry.
        XCTAssertEqual(atan2(view.headers[1].chevron.transform.m12, view.headers[1].chevron.transform.m11), .pi / 2, accuracy: 0.001)
        XCTAssertNotNil(view.clips[1].layer?.animation(forKey: "apsk.accordion.height"))
        // The closing content stays drawn while it shrinks.
        view.clickHeader(at: 2)
        XCTAssertEqual(view.clips[1].content?.isHidden, false)
    }

    func testAccordionReduceMotionIsCrossFade() {
        let view = mountedAccordion(reduceMotion: true)
        view.clickHeader(at: 0)
        XCTAssertEqual(view.lastMotion, .crossFade(0.100))
        XCTAssertFalse(view.layer?.animationKeys()?.isEmpty ?? true, "a fade transition on the accordion layer")
        XCTAssertNil(view.clips[0].layer?.animation(forKey: "apsk.accordion.height"))
    }

    func testDisclosureGroupReportsToggle() {
        let view = APSKAppKitAccordionView(titles: ["More"], contents: [label("x")], openIndex: nil,
                                           openChangeToken: 0, toggleToken: 7)
        view.clickHeader(at: 0)
        view.clickHeader(at: 0)
        XCTAssertEqual(firedTokens.map(\.0), [7, 7])
        XCTAssertEqual(firedTokens.map(\.1), [1, 0])
    }

    // MARK: Toast motion and countdown

    func testToastMotionTokens() {
        XCTAssertEqual(APSKOverlayMotion.toastEnter(reduceMotion: false), .spring(AssetPipelineMotion.springSnappy))
        XCTAssertEqual(APSKOverlayMotion.toastExit(reduceMotion: false), .curve(AssetPipelineMotion.easeIn, 0.150))
        XCTAssertEqual(APSKOverlayMotion.toastEnter(reduceMotion: true), .crossFade(0.100))
        XCTAssertEqual(APSKOverlayMotion.toastExit(reduceMotion: true), .crossFade(0.100))
        let exit = APSKOverlayMotion.toastExit(reduceMotion: false).animation(keyPath: "opacity", from: 1, to: 0)
        XCTAssertEqual(exit.duration, AssetPipelineMotion.durationFast)
        XCTAssertEqual(exit.timingFunction, AssetPipelineMotion.easeIn.timingFunction)
    }

    func testCountdownPausesAndResumesWithTimeLeft() {
        var now: TimeInterval = 100
        var scheduled: [(TimeInterval, DispatchWorkItem)] = []
        var expired = 0
        let countdown = APSKToastCountdown(total: 4, clock: { now }, schedule: { scheduled.append(($0, $1)) }) { expired += 1 }
        countdown.start()
        XCTAssertEqual(scheduled.last?.0, 4)
        now += 1.5
        countdown.setPointerInside(true)
        XCTAssertTrue(scheduled.last!.1.isCancelled)
        XCTAssertEqual(countdown.remaining, 2.5, accuracy: 0.0001)
        countdown.setFocusInside(true)
        countdown.setPointerInside(false)
        XCTAssertEqual(scheduled.count, 1, "focus still inside keeps it paused")
        now += 10
        countdown.setFocusInside(false)
        XCTAssertEqual(scheduled.count, 2)
        XCTAssertEqual(scheduled.last!.0, 2.5, accuracy: 0.0001)
        scheduled.last!.1.perform()
        XCTAssertEqual(expired, 1)
        // One work item per countdown: the first was cancelled, not run.
        scheduled.first!.1.perform()
        XCTAssertEqual(expired, 1)
    }

    private func mountedToast(reduceMotion: Bool = false, dismissAfter: TimeInterval = 0,
                              inWindow: Bool = true) -> APSKAppKitToastView {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: dismissAfter, pausesOnHover: true,
                                        closeToken: 11, actionToken: 12, dismissToken: 13)
        toast.reduceMotionOverride = reduceMotion
        toast.voiceOverOverride = false
        toast.frame = NSRect(x: 0, y: 0, width: 320, height: 48)
        toast.layoutSubtreeIfNeeded()
        if inWindow { mount(toast) }
        return toast
    }

    func testToastCloseButtonHitAreaAndLabel() {
        let toast = mountedToast()
        XCTAssertEqual(toast.closeButton?.frame.size, NSSize(width: 44, height: 44))
        XCTAssertEqual(toast.closeButton?.accessibilityLabel(), "Close")
    }

    func testToastEnterAndExitCallbacks() {
        let toast = mountedToast()
        toast.present()
        XCTAssertEqual(toast.lastMotion, .spring(AssetPipelineMotion.springSnappy))
        XCTAssertNotNil(toast.layer?.animation(forKey: "apsk.toast.rise"))
        var exits: [APSKToastExit] = []
        toast.onExit = { exits.append($0) }
        let left = expectation(description: "left")
        toast.onExit = { exits.append($0); left.fulfill() }
        toast.leave(.close)
        wait(for: [left], timeout: 2)
        XCTAssertTrue(toast.isParked, "it rests clear in its slot")
        XCTAssertFalse(toast.isHidden, "a hide would detach it from a stack view")
        XCTAssertEqual(toast.layer?.opacity, 0)
        XCTAssertNil(toast.parkedSize, "a toast placed by frame keeps its frame")
        toast.superview?.layoutSubtreeIfNeeded()
        XCTAssertEqual(toast.frame.height, 48)
        XCTAssertEqual(exits, [.close])
        XCTAssertEqual(firedTokens.map(\.0), [11, 13])
        firedTokens = []
        toast.present()
        let action = expectation(description: "action")
        toast.onExit = { _ in action.fulfill() }
        toast.leave(.action)
        wait(for: [action], timeout: 2)
        XCTAssertEqual(firedTokens.map(\.0), [12, 13])
    }

    /// The end of the exit stays cheap (lane row effect_80_toast_close): the
    /// toast keeps its stack slot, the slot collapses on the next layout
    /// with no layout pass forced now (no click or key press came in the
    /// last frame), the tokens fire once each on the next
    /// main-queue turn, and presenting again restores the toast.
    func testToastParksInItsStackSlotAndFiresTokensOnTheNextTurn() throws {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: false,
                                        closeToken: 11, actionToken: 12, dismissToken: 13)
        toast.reduceMotionOverride = false
        toast.voiceOverOverride = false
        // No press in the last frame: the slot collapses in the park's turn.
        toast.lastInputAgeOverride = { .infinity }
        // The lane's path: presented at make time (before it has a window),
        // then arranged the way the renderer adds children.
        toast.present()
        XCTAssertTrue(toast.isPresentPending)
        let stack = NSStackView()
        [label("Above"), toast, label("Below")].forEach(stack.addArrangedSubview)
        stack.orientation = .vertical
        stack.frame = NSRect(x: 0, y: 0, width: 320, height: 160)
        let window = mount(stack, height: 160)
        XCTAssertTrue(toast.isShown, "it came in when mounted")
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight)

        toast.leave(.close)
        toast.finishLeaving(.close)
        XCTAssertTrue(toast.isParked)
        XCTAssertFalse(toast.isHidden)
        XCTAssertTrue(stack.arrangedSubviews.contains(toast), "it stays an arranged subview")
        XCTAssertTrue(stack.views.contains(toast), "it is not detached")
        XCTAssertEqual(toast.layer?.opacity, 0)
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight, "no layout pass ran at the end of the exit")
        XCTAssertTrue(firedTokens.isEmpty, "the tokens wait for the next main-queue turn")
        XCTAssertNil(toast.hitTest(NSPoint(x: 10, y: 10)), "a parked toast takes no clicks")
        XCTAssertEqual(toast.accessibilityChildren()?.count, 0)
        XCTAssertFalse(toast.closeButton?.acceptsFirstResponder ?? true)

        let fired = expectation(description: "tokens fired")
        toast.onExit = { _ in fired.fulfill() }
        wait(for: [fired], timeout: 2)
        XCTAssertEqual(firedTokens.map(\.0), [11, 13], "close, then dismiss")
        // The transaction's own completion still arrives; it fires nothing more.
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(firedTokens.map(\.0), [11, 13], "each token fires once")
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0, "the slot is collapsed at rest")
        XCTAssertTrue(stack.arrangedSubviews.contains(toast))

        toast.present()
        XCTAssertFalse(toast.isParked)
        XCTAssertEqual(toast.parkedSize?.height.isActive, false)
        XCTAssertEqual(toast.layer?.opacity, 1)
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight, "presenting again restores the slot")
        XCTAssertNotNil(toast.hitTest(NSPoint(x: toast.frame.midX, y: toast.frame.midY)))
    }

    /// After the exit the stack lays out as it did before the toast came in
    /// (review cd299737, MAJOR 1): the neighbors sit where they sat, with no
    /// leftover spacing and no empty slot, in a vertical and a horizontal
    /// stack, with the toast between its neighbors and after them; presenting
    /// again gives the toast its slot and spacing back.
    func testParkedToastLeavesItsStackAsBeforeItCameIn() {
        for orientation in [NSUserInterfaceLayoutOrientation.vertical, .horizontal] {
            for last in [false, true] {
                checkParkedToastLeavesItsStackAsBefore(orientation, last: last)
            }
        }
    }

    private func checkParkedToastLeavesItsStackAsBefore(_ orientation: NSUserInterfaceLayoutOrientation, last: Bool) {
        let name = "\(orientation == .vertical ? "vertical" : "horizontal") \(last ? "last" : "middle")"
        firedTokens = []
        let neighbors = [label("Above"), label("Below")]
        let stack = NSStackView()
        neighbors.forEach(stack.addArrangedSubview)
        stack.orientation = orientation
        stack.spacing = 8
        let size = orientation == .vertical ? NSSize(width: 320, height: 160) : NSSize(width: 640, height: 80)
        stack.frame = NSRect(origin: .zero, size: size)
        let window = mount(stack, width: size.width, height: size.height)
        // The neighbors' frames, then the stack's fitting size: a toast after
        // its neighbors in a stack wider or taller than its content moves
        // nothing, so its slot shows in the size the stack asks for.
        func measure() -> [NSRect] {
            neighbors.map(\.frame) + [NSRect(origin: .zero, size: stack.fittingSize)]
        }
        window.layoutIfNeeded()
        let before = measure()

        // The lane's path: presented at make time, then arranged.
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: false,
                                        closeToken: 11, actionToken: 12, dismissToken: 13)
        toast.reduceMotionOverride = false
        toast.voiceOverOverride = false
        // No press in the last frame: the slot collapses in the park's turn.
        toast.lastInputAgeOverride = { .infinity }
        toast.present()
        if last { stack.addArrangedSubview(toast) } else { stack.insertArrangedSubview(toast, at: 1) }
        XCTAssertTrue(toast.isShown, "\(name): it came in when mounted")
        window.layoutIfNeeded()
        let presented = measure()
        XCTAssertNotEqual(presented, before, "\(name): the toast takes a slot")

        let left = expectation(description: "\(name) left")
        toast.onExit = { _ in left.fulfill() }
        toast.leave(.close)
        toast.finishLeaving(.close)
        wait(for: [left], timeout: 2)
        window.layoutIfNeeded()
        let parked = measure()
        print("ToastStackSlot window \(name): before \(before) presented \(presented) parked \(parked)")
        XCTAssertEqual(parked, before, "\(name): the neighbors sit where they sat before the toast came in")
        XCTAssertTrue(stack.arrangedSubviews.contains(toast), "\(name): it stays an arranged subview")

        toast.present()
        window.layoutIfNeeded()
        XCTAssertEqual(measure(), presented, "\(name): presenting again restores the slot")
        stack.arrangedSubviews.forEach {
            XCTAssertEqual(stack.customSpacing(after: $0), NSStackView.useDefaultSpacing,
                           "\(name): presenting again restores the spacing")
        }
    }

    func testToastTimesOutAndPausesWhilePointerInside() {
        let toast = mountedToast(dismissAfter: 0.3)
        toast.present()
        toast.countdown?.setPointerInside(true)
        let wait1 = expectation(description: "paused")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { wait1.fulfill() }
        wait(for: [wait1], timeout: 2)
        XCTAssertFalse(toast.isHidden, "paused while the pointer is inside")
        let gone = expectation(description: "timeout")
        toast.onExit = { reason in XCTAssertEqual(reason, .timeout); gone.fulfill() }
        toast.countdown?.setPointerInside(false)
        wait(for: [gone], timeout: 2)
        XCTAssertEqual(firedTokens.map(\.0), [13], "a timeout fires only on_dismiss")
    }

    func testRapidRetogglesHideContentOnlyForTheLatestClose() throws {
        let view = mountedAccordion(open: 0)
        let content = try XCTUnwrap(view.clips[0].content)
        let duration = AssetPipelineMotion.springSmooth.settleDuration
        func spin(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        view.setOpenIndex(nil, animated: true)
        spin(duration * 0.5)
        view.setOpenIndex(0, animated: true)
        view.setOpenIndex(nil, animated: true)
        // Past the first close's hide time, inside the second close's spring.
        spin(duration * 0.5 + 0.12)
        XCTAssertFalse(content.isHidden, "the first close's hide is stale and does nothing")
        spin(duration * 0.5)
        XCTAssertTrue(content.isHidden, "the latest close hides it when its spring ends")
    }

    func testCountdownNeverRestartsAfterTheToastLeft() {
        var scheduled: [(TimeInterval, DispatchWorkItem)] = []
        let countdown = APSKToastCountdown(total: 4, clock: { 0 }, schedule: { scheduled.append(($0, $1)) }) {}
        countdown.setPointerInside(true)
        countdown.setPointerInside(false)
        XCTAssertTrue(scheduled.isEmpty, "nothing runs before the toast is presented")
        countdown.start()
        countdown.setPointerInside(true)
        countdown.cancel()
        XCTAssertTrue(countdown.isStopped)
        countdown.setPointerInside(false)
        countdown.setFocusInside(true)
        countdown.setFocusInside(false)
        XCTAssertEqual(scheduled.count, 1, "a pointer or focus leaving after the toast left schedules nothing")
        countdown.start()
        XCTAssertFalse(countdown.isStopped)
        XCTAssertEqual(scheduled.count, 2)
    }

    /// The tracker the UIKit toast feeds from
    /// `UIAccessibility.elementFocusedNotification`: VoiceOver focus on the
    /// message pauses the countdown, and focus leaving resumes it with the
    /// time that was left.
    func testAssistiveFocusOnTheMessagePausesTheCountdown() {
        var now: TimeInterval = 0
        var scheduled: [(TimeInterval, DispatchWorkItem)] = []
        let countdown = APSKToastCountdown(total: 4, clock: { now }, schedule: { scheduled.append(($0, $1)) }) {}
        let focus = APSKToastFocus { countdown.setFocusInside($0) }
        let screen = NSView()
        let toast = NSView()
        let message = NSTextField(labelWithString: "Draft saved")
        let elsewhere = NSButton(title: "Elsewhere", target: nil, action: nil)
        toast.addSubview(message)
        screen.addSubview(toast)
        screen.addSubview(elsewhere)
        let parent: (AnyObject) -> AnyObject? = { ($0 as? NSView)?.superview }
        countdown.start()
        now = 1
        focus.assistiveFocusMoved(to: message, container: toast, parent: parent)
        XCTAssertTrue(countdown.isPaused)
        XCTAssertFalse(countdown.isRunning)
        XCTAssertTrue(scheduled[0].1.isCancelled)
        XCTAssertEqual(countdown.remaining, 3, accuracy: 0.0001)
        now = 30
        focus.assistiveFocusMoved(to: elsewhere, container: toast, parent: parent)
        XCTAssertTrue(countdown.isRunning)
        XCTAssertEqual(scheduled.last!.0, 3, accuracy: 0.0001, "resumes with the time that was left")
        // Keyboard focus counts on its own: both must leave.
        focus.keyboardFocusMoved(inside: true)
        focus.assistiveFocusMoved(to: message, container: toast, parent: parent)
        focus.keyboardFocusMoved(inside: false)
        XCTAssertTrue(countdown.isPaused, "VoiceOver focus is still on the message")
        focus.assistiveFocusMoved(to: nil, container: toast, parent: parent)
        XCTAssertFalse(countdown.isPaused)
    }

    func testToastWaitsForAWindowBeforeItComesIn() {
        let toast = mountedToast(dismissAfter: 4, inWindow: false)
        toast.present()
        XCTAssertFalse(toast.isShown)
        XCTAssertFalse(toast.isHidden, "it keeps its place in the layout")
        XCTAssertEqual(toast.layer?.opacity, 0, "drawn clear until it is in a window")
        XCTAssertTrue(toast.isPresentPending)
        XCTAssertEqual(toast.countdown?.isRunning, false, "no countdown runs unseen")
        mount(toast)
        XCTAssertTrue(toast.isShown)
        XCTAssertFalse(toast.isHidden)
        XCTAssertEqual(toast.countdown?.isRunning, true)
        XCTAssertNotNil(toast.layer?.animation(forKey: "apsk.toast.opacity"))
        XCTAssertEqual(toast.layer?.opacity, 1)
        let pending = mountedToast(inWindow: false)
        pending.present()
        pending.leave(.close)
        XCTAssertTrue(pending.isHidden, "leaving before it came in hides it")
        XCTAssertFalse(pending.isPresentPending)
    }

    func testToastAnnouncesItsMessageAndKeepsAHostHide() {
        let toast = mountedToast()
        toast.present()
        XCTAssertEqual(toast.lastAnnouncement, "Saved")
        let hidden = mountedToast(inWindow: false)
        hidden.isHidden = true
        mount(hidden)
        hidden.present()
        XCTAssertTrue(hidden.isShown)
        XCTAssertTrue(hidden.isHidden, "the host's hidden stays")
        XCTAssertNil(hidden.lastAnnouncement)
    }

    /// A host un-hide lifts only its own hide: a toast that was never
    /// presented stays hidden, and a presented one comes back.
    func testHostUnhideNeverShowsAToastThatWasNotPresented() {
        let toast = mountedToast()
        XCTAssertTrue(toast.isHidden)
        toast.isHidden = false
        XCTAssertTrue(toast.isHidden, "not presented, so it stays hidden")
        XCTAssertFalse(toast.isHiddenByHost)
        toast.present()
        XCTAssertFalse(toast.isHidden)
        toast.isHidden = true
        XCTAssertTrue(toast.isHidden)
        XCTAssertTrue(toast.isHiddenByHost)
        toast.isHidden = false
        XCTAssertFalse(toast.isHidden, "shown, so the host's un-hide brings it back")
    }

    /// VoiceOver on macOS gives no signal when its cursor lands on the
    /// message, so while it runs the countdown holds; it resumes with the
    /// time left once VoiceOver stops.
    func testVoiceOverRunningHoldsTheCountdown() {
        let toast = mountedToast(dismissAfter: 0.3)
        toast.voiceOverOverride = true
        toast.present()
        XCTAssertTrue(toast.focus.isScreenReaderHolding)
        XCTAssertEqual(toast.countdown?.isRunning, false, "held while VoiceOver runs")
        let wait1 = expectation(description: "held")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { wait1.fulfill() }
        wait(for: [wait1], timeout: 2)
        XCTAssertFalse(toast.isHidden, "still shown after its dismiss time")
        let gone = expectation(description: "timeout")
        toast.onExit = { reason in XCTAssertEqual(reason, .timeout); gone.fulfill() }
        toast.voiceOverOverride = false
        XCTAssertEqual(toast.countdown?.isRunning, true)
        wait(for: [gone], timeout: 2)
    }

    /// The entry points the lane drives report what they did, so a hook that
    /// finds the wrong view, or a call that changes nothing, can fail.
    func testDriveEntryPointsReportWhatTheyDid() {
        let accordion = mountedAccordion(open: 0)
        let accordionPointer = Unmanaged.passUnretained(accordion as NSView).toOpaque()
        XCTAssertEqual(apskAccordionClickHeader(accordionPointer, 1), APSKDriveStatus.drove.rawValue)
        XCTAssertEqual(accordion.openIndex, 1)
        XCTAssertEqual(apskAccordionClickHeader(accordionPointer, 7), APSKDriveStatus.unchanged.rawValue)

        let toast = mountedToast()
        let toastPointer = Unmanaged.passUnretained(toast as NSView).toOpaque()
        XCTAssertEqual(apskToastLeave(toastPointer, 0), APSKDriveStatus.unchanged.rawValue, "not shown yet")
        XCTAssertEqual(apskToastPresent(toastPointer), APSKDriveStatus.drove.rawValue)
        XCTAssertEqual(apskToastPresent(toastPointer), APSKDriveStatus.unchanged.rawValue, "already shown")
        XCTAssertEqual(apskToastLeave(toastPointer, 0), APSKDriveStatus.drove.rawValue)
        XCTAssertEqual(apskToastPresent(toastPointer), APSKDriveStatus.drove.rawValue, "comes back while leaving")

        XCTAssertEqual(apskAccordionClickHeader(toastPointer, 0), APSKDriveStatus.wrongView.rawValue)
        XCTAssertEqual(apskToastPresent(accordionPointer), APSKDriveStatus.wrongView.rawValue)
        XCTAssertEqual(apskToastLeave(accordionPointer, 0), APSKDriveStatus.wrongView.rawValue)
    }

    func testEscapeLeavesTheToastAsTheCloseButtonDoes() {
        let toast = mountedToast()
        toast.present()
        let left = expectation(description: "left")
        toast.onExit = { reason in XCTAssertEqual(reason, .close); left.fulfill() }
        toast.cancelOperation(nil)
        wait(for: [left], timeout: 2)
        XCTAssertEqual(firedTokens.map(\.0), [11, 13])
    }

    func testKeyboardFocusOnTheActionButtonPausesTheCountdown() throws {
        let toast = mountedToast(dismissAfter: 4)
        toast.present()
        let action = try XCTUnwrap(toast.actionButton)
        XCTAssertTrue(toast.countdown?.isRunning ?? false)
        action.onFocusChange?(true)
        XCTAssertEqual(toast.countdown?.isPaused, true)
        // Focus moving from the action to the X keeps it paused.
        action.onFocusChange?(false)
        toast.closeButton?.onFocusChange?(true)
        XCTAssertEqual(toast.countdown?.isPaused, true)
        toast.closeButton?.onFocusChange?(false)
        XCTAssertEqual(toast.countdown?.isPaused, false)
        XCTAssertEqual(toast.countdown?.isRunning, true)
    }

    func testToastReduceMotionIsCrossFade() {
        let toast = mountedToast(reduceMotion: true)
        toast.present()
        XCTAssertEqual(toast.lastMotion, .crossFade(0.100))
        XCTAssertNil(toast.layer?.animation(forKey: "apsk.toast.rise"))
    }

    // MARK: Share button, popover trigger, state cursor

    func testShareButtonPhases() {
        let button = APSKAppKitShareButton(label: "Share", sharedLabel: "Shared", items: [URL(string: "https://example.com")!])
        button.setAccessibilityLabel("Share invoice 2041")
        XCTAssertEqual(button.title, "Share", "the icon is the image; the title has no padding")
        XCTAssertNotNil(button.image)
        XCTAssertEqual(button.imagePosition, .imageLeading)
        var phases: [APSKSharePhase] = []
        button.onPhaseChange = { phases.append($0) }
        let picker = NSSharingServicePicker(items: button.items)
        button.beginSharing()
        XCTAssertEqual(button.phase, .busy, "busy while the picker is open")
        XCTAssertFalse(button.isEnabled)
        XCTAssertEqual(button.accessibilityLabel(), "Share invoice 2041, busy")
        button.sharingServicePicker(picker, didChoose: nil)
        XCTAssertEqual(button.phase, .rest, "dismissing the picker returns to rest")
        XCTAssertTrue(button.isEnabled)
        XCTAssertEqual(button.accessibilityLabel(), "Share invoice 2041", "the host's label comes back")
        button.showShared()
        XCTAssertEqual(button.phase, .shared)
        XCTAssertEqual(button.accessibilityLabel(), "Shared")
        XCTAssertEqual(APSKSharePhase.successHold, AssetPipelineMotion.holdSuccess)
        let rest = expectation(description: "rest")
        DispatchQueue.main.asyncAfter(deadline: .now() + AssetPipelineMotion.holdSuccess + 0.1) { rest.fulfill() }
        wait(for: [rest], timeout: 3)
        XCTAssertEqual(phases, [.busy, .rest, .shared, .rest])
    }

    /// The share button answers its size without asking its SwiftUI bezel,
    /// and the answer is AppKit's own for the same image and title.
    func testShareButtonSizeMatchesAppKitAndItsIconIsDrawnOnce() {
        let button = APSKAppKitShareButton(label: "Share", sharedLabel: "Shared to Mail", items: [URL(string: "https://example.com")!])
        let other = APSKAppKitShareButton(label: "Send", sharedLabel: "Sent", items: [URL(string: "https://example.com")!])
        XCTAssertTrue(button.image === other.image, "one icon image for every share button in an appearance")
        for title in ["Share", "Shared to Mail", "W", "A much longer share label", ""] {
            let stock = NSButton(frame: .zero)
            stock.bezelStyle = .push
            stock.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
            stock.imagePosition = .imageLeading
            stock.imageHugsTitle = true
            stock.image = button.image
            stock.title = title
            button.title = title
            XCTAssertEqual(button.intrinsicContentSize, stock.intrinsicContentSize, "title \(title)")
        }
    }

    /// The toast's action button is the same borderless semibold button it
    /// was, built without sizing a bordered push button first.
    func testToastActionButtonIsBorderlessSemiboldAtAppKitsSize() throws {
        let toast = APSKAppKitToastView(message: "Draft saved", actionLabel: "Undo", closeLabel: "Close", dismissAfter: 0,
                                        pausesOnHover: false, closeToken: 0, actionToken: 0, dismissToken: 0)
        let action = try XCTUnwrap(toast.actionButton)
        XCTAssertFalse(action.isBordered)
        XCTAssertEqual(action.title, "Undo")
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        XCTAssertEqual(action.font, font)
        let stock = NSButton(title: "Undo", target: nil, action: nil)
        stock.isBordered = false
        stock.font = font
        XCTAssertEqual(action.intrinsicContentSize, stock.intrinsicContentSize)
        XCTAssertEqual(action.lineBreakMode, .byTruncatingTail, "one line, cut with an ellipsis")
        XCTAssertEqual(action.cell?.wraps, false)
    }

    func testShareItemsCarryTheTitle() throws {
        let titled = apskShareItems(address: "https://example.com/invoices/2041", title: "Invoice 2041", text: "Due Friday")
        XCTAssertEqual(titled.count, 2)
        let preview = try XCTUnwrap(titled[0] as? NSPreviewRepresentingActivityItem)
        XCTAssertEqual(preview.title, "Invoice 2041")
        XCTAssertEqual(preview.item as? URL, URL(string: "https://example.com/invoices/2041"))
        XCTAssertEqual(titled[1] as? String, "Due Friday")
        let plain = apskShareItems(address: "https://example.com", title: nil, text: nil)
        XCTAssertEqual(plain.count, 1)
        XCTAssertEqual(plain[0] as? URL, URL(string: "https://example.com"))
    }

    /// One `arrow_edge` opens the popover on the same side on every
    /// platform: the arrow sits on the popover edge that faces the trigger.
    /// The web's `arrow_side` (src/ui/renderers/web/overlays.cr) maps top,
    /// bottom, leading, trailing to bottom, top, trailing, leading, which
    /// this table mirrors for macOS and iOS.
    func testPopoverSideFromArrowEdgeMatchesEveryPlatform() {
        // (arrow_edge, side, macOS trigger edge, iOS arrow direction)
        let table: [(Int32, APSKPopoverSide, NSRectEdge, APSKPopoverSide.ArrowPointing)] = [
            (0, .below, .maxY, .up),
            (1, .above, .minY, .down),
            (2, .trailing, .maxX, .left),
            (3, .leading, .minX, .right),
            (9, .above, .minY, .down),
        ]
        for (raw, side, edge, arrow) in table {
            let opening = APSKPopoverSide.opening(forArrowEdge: raw)
            XCTAssertEqual(opening, side, "arrow_edge \(raw)")
            XCTAssertEqual(apskPopoverEdge(raw), edge, "macOS edge for arrow_edge \(raw)")
            XCTAssertEqual(opening.arrowPointing, arrow, "iOS arrow for arrow_edge \(raw)")
        }
    }

    /// In a right-to-left layout leading and trailing swap physical sides,
    /// as `position-area: inline-start / inline-end` does on the web.
    func testPopoverSidesMirrorInRightToLeft() {
        // (arrow_edge, macOS edge in RTL, iOS arrow in RTL)
        let table: [(Int32, NSRectEdge, APSKPopoverSide.ArrowPointing)] = [
            (0, .maxY, .up),
            (1, .minY, .down),
            (2, .minX, .right),
            (3, .maxX, .left),
        ]
        for (raw, edge, arrow) in table {
            XCTAssertEqual(apskPopoverEdge(apskPopoverEdge(raw), rightToLeft: true), edge, "macOS RTL edge for arrow_edge \(raw)")
            XCTAssertEqual(apskPopoverEdge(apskPopoverEdge(raw), rightToLeft: false), apskPopoverEdge(raw))
            let side = APSKPopoverSide.opening(forArrowEdge: raw)
            XCTAssertEqual(side.arrowPointing(rightToLeft: true), arrow, "iOS RTL arrow for arrow_edge \(raw)")
            XCTAssertEqual(side.arrowPointing(rightToLeft: false), side.arrowPointing)
        }
    }

    func testPopoverEdgesFromArrowEdge() {
        XCTAssertEqual(apskPopoverEdge(0), .maxY)
        XCTAssertEqual(apskPopoverEdge(1), .minY)
        XCTAssertEqual(apskPopoverEdge(2), .maxX)
        XCTAssertEqual(apskPopoverEdge(3), .minX)
    }

    func testStateCursorSwitchesWhenDisabled() {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
        host.wantsLayer = true
        let effect = APSKStateCursorEffect(name: .pointingHand)
        effect.attach(to: host.layer!)
        XCTAssertEqual(host.trackingAreas.count, 1)
        XCTAssertTrue(host.trackingAreas[0].options.contains(.cursorUpdate))
        XCTAssertEqual(effect.currentCursor, .pointingHand)
        effect.apply(state: .disabled)
        XCTAssertEqual(effect.currentCursor, .operationNotAllowed)
        effect.apply(state: .rest)
        XCTAssertEqual(effect.currentCursor, .pointingHand)
        effect.detach()
        XCTAssertTrue(host.trackingAreas.isEmpty)
        XCTAssertEqual(APSKStateCursorName(rawValue: 3), .openHand)
    }

    // MARK: Source rule

    func testNewFilesScheduleNoPerFrameTimer() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/AssetPipelineSwiftKit")
        let files = ["Overlays/APSKOverlayRules.swift", "AppKitLeaves/AppKitAccordion.swift", "AppKitLeaves/AppKitToast.swift",
                     "AppKitLeaves/AppKitShareButton.swift", "AppKitLeaves/AppKitPopoverTrigger.swift",
                     "AppKitLeaves/AppKitStateCursor.swift", "UIKitLeaves/UIKitAccordion.swift", "UIKitLeaves/UIKitToast.swift"]
        for file in files {
            let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            for banned in ["CADisplayLink", "Timer(", "Timer.", "DispatchSourceTimer", "makeTimerSource", "TimelineView"] {
                XCTAssertFalse(code.contains(banned), "\(file) uses \(banned)")
            }
        }
    }
}
#endif
