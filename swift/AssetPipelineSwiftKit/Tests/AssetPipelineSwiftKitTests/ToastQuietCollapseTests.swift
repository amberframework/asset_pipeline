// ToastQuietCollapseTests — lane row effect_80_toast_close: the end of a
// toast's exit and the collapse of its stack slot. The exit ends on a
// main-queue turn of its own when the motion ends; the parked toast takes
// no clicks, keyboard focus or accessibility focus at once, and its slot
// (whose collapse moves every view after it) collapses on a turn with no
// click or key press in the last frame, or after `collapseWaitLimit`.
// These tests open windows, so they run on the minis.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

/// Records every token the Swift side fires.
private var firedTokens: [UInt64] = []
private let recordToken: @convention(c) (UInt64, Double) -> Void = { token, _ in firedTokens.append(token) }

final class ToastQuietCollapseTests: XCTestCase {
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

    /// A vertical stack in an off-screen window: a label, the presented
    /// toast, a label. `pressAge` stands in for the seconds since the last
    /// click or key press.
    private func mountedStack(pressAge: @escaping () -> TimeInterval)
        -> (toast: APSKAppKitToastView, stack: NSStackView, below: NSView, window: NSWindow) {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: false,
                                        closeToken: 11, actionToken: 12, dismissToken: 13)
        toast.reduceMotionOverride = false
        toast.voiceOverOverride = false
        toast.lastInputAgeOverride = pressAge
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

    /// Runs the main run loop until `condition` holds or `timeout` passes.
    private func runUntil(timeout: TimeInterval, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
    }

    /// A press in the last frame: the toast parks at once (no clicks, no
    /// keyboard or accessibility focus) and keeps its slot and spacing; the
    /// slot collapses on the first turn after the presses stop, and the
    /// neighbors then sit where they sat before it came in.
    func testSlotWaitsForATurnWithNoRecentPress() {
        var pressAge: TimeInterval = 0
        let (toast, stack, below, window) = mountedStack { pressAge }
        let belowWithToast = below.frame
        toast.window?.makeFirstResponder(toast.closeButton)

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

        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        window.layoutIfNeeded()
        XCTAssertFalse(toast.isSlotCollapsed, "presses keep coming")
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight, "the slot holds while presses come")
        XCTAssertEqual(below.frame, belowWithToast, "the views after it stay put")

        pressAge = 1
        runUntil(timeout: 1) { toast.isSlotCollapsed }
        XCTAssertTrue(toast.isSlotCollapsed, "the first quiet turn collapses the slot")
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

    /// With no press in the last frame the slot collapses in the park's own
    /// turn (no layout pass forced; the next display cycle lays it out).
    func testSlotCollapsesAtOnceOnAQuietTurn() {
        let (toast, _, _, window) = mountedStack { 1 }
        toast.leave(.close)
        toast.finishLeaving(.close)
        XCTAssertTrue(toast.isSlotCollapsed)
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight, "no layout pass ran at the end of the exit")
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0)
    }

    /// Presses that never stop hold the collapse for `collapseWaitLimit`
    /// at most.
    func testSlotCollapsesAfterTheWaitLimitWhilePressesKeepComing() {
        let (toast, _, _, window) = mountedStack { 0 }
        toast.leave(.close)
        toast.finishLeaving(.close)
        let parkedAt = Date()
        runUntil(timeout: APSKAppKitToastView.collapseWaitLimit + 1) { toast.isSlotCollapsed }
        XCTAssertTrue(toast.isSlotCollapsed)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(parkedAt), APSKAppKitToastView.collapseWaitLimit - 0.05)
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, 0)
    }

    /// Presented again while its collapse waits, the toast keeps its slot:
    /// the waiting collapse never runs.
    func testPresentWhileTheCollapseWaitsKeepsTheSlot() {
        var pressAge: TimeInterval = 0
        let (toast, _, _, window) = mountedStack { pressAge }
        toast.leave(.close)
        toast.finishLeaving(.close)
        XCTAssertFalse(toast.isSlotCollapsed)
        toast.present()
        pressAge = 1
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertFalse(toast.isParked)
        XCTAssertFalse(toast.isSlotCollapsed)
        window.layoutIfNeeded()
        XCTAssertEqual(toast.frame.height, APSKToastMetrics.minHeight)
    }

    /// The exit ends by itself when its motion ends; an exit cut short by
    /// `present()` never ends the exit after it, and each token fires once.
    func testEachExitEndsOnceAndOnlyItsOwn() {
        let (toast, _, _, _) = mountedStack { 1 }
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
        // Core Animation's completions of both exits still arrive; they end
        // nothing more.
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(exits, [.action])
        XCTAssertEqual(firedTokens, [12, 13], "action, then dismiss, once each")
    }

    /// A toast in no window collapses at once: no click can wait on it.
    func testWindowFreeParkCollapsesAtOnce() {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: nil, closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: false,
                                        closeToken: 11, actionToken: 12, dismissToken: 13)
        toast.lastInputAgeOverride = { 0 }
        let stack = NSStackView(views: [NSTextField(labelWithString: "Above"), toast])
        stack.orientation = .vertical
        toast.park()
        XCTAssertTrue(toast.isSlotCollapsed)
        toast.unpark()
        XCTAssertFalse(toast.isSlotCollapsed)
    }
}
#endif
