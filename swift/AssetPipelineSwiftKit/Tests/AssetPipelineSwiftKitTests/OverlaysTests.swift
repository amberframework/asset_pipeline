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
    override func setUp() {
        super.setUp()
        firedTokens = []
        APSKRuntime._installTestTrampoline(recordToken)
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

    private func mountedToast(reduceMotion: Bool = false, dismissAfter: TimeInterval = 0) -> APSKAppKitToastView {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: dismissAfter, pausesOnHover: true,
                                        closeToken: 11, actionToken: 12, dismissToken: 13)
        toast.reduceMotionOverride = reduceMotion
        toast.frame = NSRect(x: 0, y: 0, width: 320, height: 48)
        toast.layoutSubtreeIfNeeded()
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
        XCTAssertTrue(toast.isHidden)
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

    func testToastReduceMotionIsCrossFade() {
        let toast = mountedToast(reduceMotion: true)
        toast.present()
        XCTAssertEqual(toast.lastMotion, .crossFade(0.100))
        XCTAssertNil(toast.layer?.animation(forKey: "apsk.toast.rise"))
    }

    // MARK: Share button, popover trigger, state cursor

    func testShareButtonPhases() {
        let button = APSKAppKitShareButton(label: "Share", sharedLabel: "Shared", items: [URL(string: "https://example.com")!])
        var phases: [APSKSharePhase] = []
        button.onPhaseChange = { phases.append($0) }
        let picker = NSSharingServicePicker(items: button.items)
        button.sharingServicePicker(picker, didChoose: nil)
        XCTAssertEqual(button.phase, .rest, "dismissing the picker stays at rest")
        button.showShared()
        XCTAssertEqual(button.phase, .shared)
        XCTAssertEqual(button.accessibilityLabel(), "Shared")
        XCTAssertEqual(APSKSharePhase.successHold, AssetPipelineMotion.holdSuccess)
        let rest = expectation(description: "rest")
        DispatchQueue.main.asyncAfter(deadline: .now() + AssetPipelineMotion.holdSuccess + 0.1) { rest.fulfill() }
        wait(for: [rest], timeout: 3)
        XCTAssertEqual(phases, [.shared, .rest])
    }

    func testPopoverEdgesFromArrowEdge() {
        XCTAssertEqual(apskPopoverEdge(0), .maxY)
        XCTAssertEqual(apskPopoverEdge(1), .minY)
        XCTAssertEqual(apskPopoverEdge(2), .minX)
        XCTAssertEqual(apskPopoverEdge(3), .maxX)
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
