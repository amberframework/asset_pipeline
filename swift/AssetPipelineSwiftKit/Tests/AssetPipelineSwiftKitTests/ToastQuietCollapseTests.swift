// ToastQuietCollapseTests — lane row effect_80_toast_close: the end of a
// toast's exit and the collapse of its stack slot. The exit ends on a
// main-queue turn of its own when the motion ends; the parked toast takes
// no clicks, keyboard focus or accessibility focus at once, and its slot
// (whose collapse moves every view after it) collapses on a turn with no
// click or key press in the last frame, or once `collapseWaitLimit` passed.
// The toast's clock and scheduler are replaced, so each test runs the
// scheduled work by hand. These tests open windows, so they run on the
// minis (the window-free case is in ToastStackSlotTests).

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

/// Records every token the Swift side fires.
private var firedTokens: [UInt64] = []
private let recordToken: @convention(c) (UInt64, Double) -> Void = { token, _ in firedTokens.append(token) }

/// A clock and a scheduler the test runs by hand.
private final class ManualScheduler {
    var now: TimeInterval = 100
    private(set) var items: [(delay: TimeInterval, item: DispatchWorkItem)] = []

    func schedule(_ delay: TimeInterval, _ item: DispatchWorkItem) { items.append((delay, item)) }

    /// Runs the oldest scheduled item that was not canceled, moving the
    /// clock by its delay; returns its delay, or nil when none is left.
    @discardableResult
    func runNext() -> TimeInterval? {
        while !items.isEmpty {
            let (delay, item) = items.removeFirst()
            guard !item.isCancelled else { continue }
            now += delay
            item.perform()
            return delay
        }
        return nil
    }

    var live: [(delay: TimeInterval, item: DispatchWorkItem)] { items.filter { !$0.item.isCancelled } }
}

final class ToastQuietCollapseTests: XCTestCase {
    private var windows: [NSWindow] = []
    private let frame = APSKAppKitToastView.quietInputAge

    override func setUp() {
        super.setUp()
        // Token fires an earlier test queued (the turn after its exit end)
        // run here, before the record starts.
        drainMainQueue()
        firedTokens = []
        APSKAppPressClock.reset()
        APSKRuntime._installTestTrampoline(recordToken)
    }

    override func tearDown() {
        drainMainQueue()
        windows.forEach { $0.close() }
        windows = []
        super.tearDown()
    }

    /// Runs every block already on the main queue.
    private func drainMainQueue() {
        let drained = expectation(description: "main queue drained")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 2)
    }

    /// A vertical stack in an off-screen window: a label, the presented
    /// toast, a label. `pressAge` stands in for the seconds since the last
    /// click or key press; `scheduler`, when given, replaces the clock and
    /// the main-queue scheduler.
    private func mountedStack(scheduler: ManualScheduler?, pressAge: @escaping () -> TimeInterval)
        -> (toast: APSKAppKitToastView, stack: NSStackView, below: NSView, window: NSWindow) {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: false,
                                        closeToken: 11, actionToken: 12, dismissToken: 13)
        toast.reduceMotionOverride = false
        toast.voiceOverOverride = false
        toast.lastInputAgeOverride = pressAge
        if let scheduler {
            toast.clock = { scheduler.now }
            toast.schedule = { scheduler.schedule($0, $1) }
        }
        toast.present()
        let below = NSTextField(labelWithString: "Below")
        let stack = NSStackView()
        [NSTextField(labelWithString: "Above"), toast, below].forEach(stack.addArrangedSubview)
        stack.orientation = .vertical
        stack.spacing = 8
        stack.frame = NSRect(x: 0, y: 0, width: 320, height: 160)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 320, height: 160),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(stack)
        windows.append(window)
        window.layoutIfNeeded()
        XCTAssertTrue(toast.isShown, "it came in when mounted")
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight)
        return (toast, stack, below, window)
    }

    /// The exit ends from the work item scheduled for the motion's duration,
    /// not from Core Animation's completion: running that item ends it.
    func testExitEndsWhenItsMotionEnds() {
        let scheduler = ManualScheduler()
        let (toast, _, _, window) = mountedStack(scheduler: scheduler) { .infinity }
        toast.leave(.close)
        XCTAssertTrue(toast.isLeaving)
        let fade = toast.layer?.animation(forKey: "apsk.toast.opacity")
        XCTAssertGreaterThan(fade?.beginTime ?? 0, 0, "the fade starts at leave(), with the scheduled end")
        XCTAssertEqual(scheduler.live.count, 1, "one scheduled end")
        XCTAssertEqual(scheduler.live.first?.delay ?? 0, APSKOverlayMotion.toastExit(reduceMotion: false).duration,
                       accuracy: 1e-9, "the end comes when the motion ends")
        scheduler.runNext()
        XCTAssertFalse(toast.isLeaving, "the scheduled item ended the exit")
        XCTAssertTrue(toast.isParked)
        XCTAssertTrue(toast.isSlotCollapsed, "no press: the slot collapses in the same turn")
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight, "no layout pass ran at the end of the exit")
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0)
    }

    /// A press in the last frame: the toast parks at once (no clicks, no
    /// keyboard or accessibility focus) and keeps its slot and spacing. The
    /// collapse waits until the last press is a frame old, waits again for
    /// a newer press, and runs on the first quiet turn (well before the wait
    /// limit); the neighbors then sit where they sat before it came in.
    func testSlotWaitsForATurnWithNoRecentPress() {
        let scheduler = ManualScheduler()
        var pressAge: TimeInterval = 0
        let (toast, stack, below, window) = mountedStack(scheduler: scheduler) { pressAge }
        let belowWithToast = below.frame
        window.makeFirstResponder(toast.closeButton)

        toast.leave(.close)
        toast.finishLeaving(.close)
        XCTAssertTrue(toast.isParked)
        XCTAssertFalse(toast.isSlotCollapsed, "a press came in the last frame")
        XCTAssertNil(toast.hitTest(NSPoint(x: 10, y: 10)), "a parked toast takes no clicks")
        XCTAssertFalse(toast.isAccessibilityElement())
        XCTAssertEqual(toast.accessibilityChildren()?.count, 0)
        XCTAssertFalse(toast.closeButton?.acceptsFirstResponder ?? true)
        XCTAssertFalse(window.firstResponder === toast.closeButton, "keyboard focus left the toast")
        stack.arrangedSubviews.forEach {
            XCTAssertEqual(stack.customSpacing(after: $0), NSStackView.useDefaultSpacing, "the spacing waits too")
        }
        XCTAssertEqual(scheduler.live.count, 1, "the exit end was canceled; one collapse waits")
        XCTAssertEqual(scheduler.live.first?.delay ?? 0, frame, accuracy: 1e-9, "it waits until the press is a frame old")
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight, "the slot holds while it waits")
        XCTAssertEqual(below.frame, belowWithToast, "the views after it stay put")

        // A newer press: the collapse waits again, until that one is a frame old.
        pressAge = frame / 4
        scheduler.runNext()
        XCTAssertFalse(toast.isSlotCollapsed)
        XCTAssertEqual(scheduler.live.first?.delay ?? 0, frame * 3 / 4, accuracy: 1e-9)

        pressAge = frame
        scheduler.runNext()
        XCTAssertTrue(toast.isSlotCollapsed, "the first quiet turn collapses the slot")
        XCTAssertLessThan(scheduler.now - 100, APSKAppKitToastView.collapseWaitLimit / 2, "well before the wait limit")
        XCTAssertTrue(scheduler.live.isEmpty)
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0)
        XCTAssertTrue(stack.arrangedSubviews.contains(toast), "it stays an arranged subview")
        XCTAssertEqual(stack.customSpacing(after: toast), 0)

        toast.present()
        XCTAssertFalse(toast.isSlotCollapsed)
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight, "presenting again restores the slot")
        XCTAssertEqual(below.frame, belowWithToast)
        XCTAssertNotNil(toast.hitTest(NSPoint(x: toast.frame.midX, y: toast.frame.midY)))
    }

    /// Presses that never stop hold the collapse until `collapseWaitLimit`
    /// has passed on the clock, and no longer.
    func testSlotCollapsesAtTheWaitLimitWhilePressesKeepComing() {
        let scheduler = ManualScheduler()
        let (toast, _, _, window) = mountedStack(scheduler: scheduler) { 0 }
        toast.leave(.close)
        toast.finishLeaving(.close)
        let parkedAt = scheduler.now
        var turns = 0
        while !toast.isSlotCollapsed, turns < 100, scheduler.runNext() != nil { turns += 1 }
        XCTAssertTrue(toast.isSlotCollapsed)
        XCTAssertEqual(scheduler.now - parkedAt, APSKAppKitToastView.collapseWaitLimit, accuracy: 1e-9,
                       "it collapses when the limit passes on the clock")
        // One wake per frame-old press, plus at most one for the remainder.
        XCTAssertLessThanOrEqual(turns, Int((APSKAppKitToastView.collapseWaitLimit / frame).rounded(.up)) + 1)
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0)
    }

    /// With no press in the last frame the slot collapses in the park's own
    /// turn (no layout pass forced; the next display cycle lays it out).
    func testSlotCollapsesAtOnceOnAQuietTurn() {
        let (toast, _, _, window) = mountedStack(scheduler: ManualScheduler()) { 1 }
        toast.leave(.close)
        toast.finishLeaving(.close)
        XCTAssertTrue(toast.isSlotCollapsed)
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight, "no layout pass ran at the end of the exit")
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0)
    }

    /// The toast with every press source replaced but one: `appPressAge`
    /// for the app's press clock (nil leaves it real), `sessionAge` for
    /// `CGEventSource`, `waiting` for the queue peek.
    private func toastReadingPresses(_ scheduler: ManualScheduler, sessionAge: TimeInterval = .infinity,
                                     waiting: @escaping () -> Bool = { false })
        -> (toast: APSKAppKitToastView, window: NSWindow) {
        let (toast, _, _, window) = mountedStack(scheduler: scheduler) { 0 }
        toast.lastInputAgeOverride = nil
        toast.sessionPressAge = { sessionAge }
        toast.pressWaiting = waiting
        return (toast, window)
    }

    /// A press the app dispatched counts on its own (the session's record
    /// reads no press, as for the clicks the tap-latency probe posts with
    /// `NSApp.postEvent`): the collapse waits until that press is a frame
    /// old, then runs.
    func testAPressTheAppDispatchedHoldsTheCollapse() {
        let scheduler = ManualScheduler()
        let (toast, window) = toastReadingPresses(scheduler)
        XCTAssertTrue(APSKAppPressClock.isWatching, "the first toast to come in starts the app's press clock")

        toast.leave(.close)
        let pressed = scheduler.now
        APSKAppPressClock.notePress(at: pressed)
        toast.finishLeaving(.close)
        XCTAssertFalse(toast.isSlotCollapsed, "a press the app dispatched in the last frame")
        XCTAssertEqual(scheduler.live.last?.delay ?? 0, frame, accuracy: 1e-9, "it waits until the press is a frame old")
        // The clock's sum can land a rounding step short of a frame, which
        // takes one more (near-zero) wait.
        while !toast.isSlotCollapsed, scheduler.runNext() != nil {}
        XCTAssertTrue(toast.isSlotCollapsed, "the first quiet turn collapses the slot")
        XCTAssertEqual(scheduler.now - pressed, frame, accuracy: 1e-6, "once the press is a frame old")
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0)
    }

    /// A hardware press in the session (`CGEventSource`) counts on its own,
    /// with the app's clock reading no press.
    func testAPressInTheSessionHoldsTheCollapse() {
        let scheduler = ManualScheduler()
        let (toast, _) = toastReadingPresses(scheduler, sessionAge: frame / 2)
        toast.leave(.close)
        toast.finishLeaving(.close)
        XCTAssertFalse(toast.isSlotCollapsed, "a session press half a frame old")
        XCTAssertEqual(scheduler.live.last?.delay ?? 0, frame / 2, accuracy: 1e-9, "it waits out the rest of the frame")
    }

    /// A press waiting in the app's queue counts as 0 s old, with both
    /// clocks reading no press; once it is gone, the next turn collapses.
    func testAPressWaitingInTheQueueHoldsTheCollapse() {
        let scheduler = ManualScheduler()
        var waiting = true
        let (toast, _) = toastReadingPresses(scheduler) { waiting }
        toast.leave(.close)
        toast.finishLeaving(.close)
        XCTAssertFalse(toast.isSlotCollapsed, "a click waits in the queue")
        XCTAssertEqual(scheduler.live.last?.delay ?? 0, frame, accuracy: 1e-9)
        waiting = false
        scheduler.runNext()
        XCTAssertTrue(toast.isSlotCollapsed)
    }

    /// The real peek sees a mouse-down the app posted to itself and has not
    /// dispatched yet, and leaves it in the queue; the real monitor records
    /// it once the app dispatches it.
    func testThePressClockSeesAPostedMouseDownWaitingThenDispatched() {
        let (_, _, _, window) = mountedStack(scheduler: nil) { 0 }
        drainPressEvents()
        XCTAssertFalse(APSKAppPressClock.isPressWaiting(), "the queue holds no press")
        let posted = ProcessInfo.processInfo.systemUptime
        guard let down = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 4, y: 4), modifierFlags: [],
                                            timestamp: posted, windowNumber: window.windowNumber, context: nil,
                                            eventNumber: 4242, clickCount: 1, pressure: 1) else {
            return XCTFail("could not make a mouse-down")
        }
        NSApp.postEvent(down, atStart: false)
        XCTAssertTrue(APSKAppPressClock.isPressWaiting(), "the posted mouse-down waits in the queue")
        XCTAssertTrue(APSKAppPressClock.isPressWaiting(), "the look left it there")
        XCTAssertEqual(APSKAppPressClock.secondsSinceLastPress(now: ProcessInfo.processInfo.systemUptime), .infinity,
                       "not dispatched yet")

        guard let dequeued = NSApp.nextEvent(matching: .leftMouseDown, until: Date(timeIntervalSinceNow: 1),
                                             inMode: .default, dequeue: true) else {
            return XCTFail("the posted mouse-down never came out of the queue")
        }
        XCTAssertEqual(dequeued.eventNumber, 4242, "the test's own mouse-down")
        let before = ProcessInfo.processInfo.systemUptime
        NSApp.sendEvent(dequeued)
        let after = ProcessInfo.processInfo.systemUptime
        XCTAssertFalse(APSKAppPressClock.isPressWaiting())
        XCTAssertLessThanOrEqual(APSKAppPressClock.secondsSinceLastPress(now: after), after - before,
                                 "the monitor stamped the dispatch")
    }

    /// Takes every press already in the app's queue out, undispatched.
    private func drainPressEvents() {
        while NSApp.nextEvent(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown],
                              until: .distantPast, inMode: .default, dequeue: true) != nil {}
    }

    /// Presented again while its collapse waits, the toast keeps its slot:
    /// the waiting collapse never runs.
    func testPresentWhileTheCollapseWaitsKeepsTheSlot() {
        let scheduler = ManualScheduler()
        var pressAge: TimeInterval = 0
        let (toast, _, _, window) = mountedStack(scheduler: scheduler) { pressAge }
        toast.leave(.close)
        toast.finishLeaving(.close)
        XCTAssertFalse(toast.isSlotCollapsed)
        toast.present()
        pressAge = 1
        while scheduler.runNext() != nil {}
        XCTAssertFalse(toast.isParked)
        XCTAssertFalse(toast.isSlotCollapsed)
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight)
    }

    /// A parked toast taken out of its stack while its collapse waits, then
    /// arranged in another stack, collapses there.
    func testToastArrangedAgainWhileItsCollapseWaitsCollapsesThere() {
        let scheduler = ManualScheduler()
        var pressAge: TimeInterval = 0
        let (toast, stack, _, window) = mountedStack(scheduler: scheduler) { pressAge }
        toast.leave(.close)
        toast.finishLeaving(.close)
        stack.removeArrangedSubview(toast)
        toast.removeFromSuperview()
        while scheduler.runNext() != nil {}
        XCTAssertFalse(toast.isSlotCollapsed, "out of a stack there is no slot to collapse")

        let other = NSStackView(views: [NSTextField(labelWithString: "Other")])
        other.orientation = .vertical
        other.frame = NSRect(x: 0, y: 0, width: 320, height: 160)
        window.contentView?.addSubview(other)
        pressAge = 0
        other.addArrangedSubview(toast)
        XCTAssertTrue(toast.isSlotCollapsed, "arranged again, it collapses there, even right after a press")
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0)
        XCTAssertEqual(other.customSpacing(after: other.arrangedSubviews[0]), 0, "and takes its spacing out")
    }

    /// A leaving toast that is presented while out of its window: the exit
    /// is over, so its scheduled end fires no tokens and parks nothing, and
    /// the toast comes in when it is back in a window.
    func testPresentWithoutAWindowEndsTheExit() {
        let scheduler = ManualScheduler()
        let (toast, stack, _, window) = mountedStack(scheduler: scheduler) { 1 }
        toast.leave(.close)
        stack.removeFromSuperview()
        toast.present()
        XCTAssertTrue(toast.isPresentPending)
        XCTAssertFalse(toast.isLeaving)
        XCTAssertTrue(scheduler.live.isEmpty, "the exit's scheduled end was canceled")
        while scheduler.runNext() != nil {}
        XCTAssertFalse(toast.isParked)
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertTrue(firedTokens.isEmpty, "no exit ended")
        window.contentView?.addSubview(stack)
        XCTAssertTrue(toast.isShown, "it came in from the window")
        XCTAssertFalse(toast.isPresentPending)
    }

    /// With the real scheduler: an exit cut short by `present()` never ends
    /// the exit after it, Core Animation's completions end nothing more, and
    /// each token fires once.
    func testEachExitEndsOnceAndOnlyItsOwn() {
        let (toast, _, _, _) = mountedStack(scheduler: nil) { 1 }
        var exits: [APSKToastExit] = []
        let left = expectation(description: "left")
        toast.onExit = { exits.append($0); left.fulfill() }
        toast.leave(.close)
        toast.present()
        toast.leave(.action)
        XCTAssertTrue(toast.isLeaving)
        wait(for: [left], timeout: 2)
        XCTAssertTrue(toast.isParked)
        XCTAssertTrue(toast.isSlotCollapsed)
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(exits, [.action])
        XCTAssertEqual(firedTokens, [12, 13], "action, then dismiss, once each")
    }
}
#endif
