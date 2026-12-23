// ActionPhaseTests — the native half of the interaction contract
// (Facades/ActionPhase.swift): pending at touch-up, busy 80 ms later,
// then the outcome Crystal reports, with one action at a time.

import XCTest
@testable import AssetPipelineSwiftKit

private func pumpMainRunloop(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
}

final class ActionPhaseTests: XCTestCase {
    func testActionMarkUsesOnlyTheActivePhaseAndStopsMovementWhenReduced() {
        for reduced in [false, true] {
            for phase: APSKActionPhaseKind in [.idle, .pending, .busy, .success, .idle, .pending, .error] {
                let mark = APSKActionMark(phase: phase, reduced: reduced)
                XCTAssertEqual(mark.showsSpinner, phase == .busy)
                XCTAssertEqual(mark.showsCheck, phase == .success)
                XCTAssertEqual(mark.spinPeriod, !reduced && phase == .busy ? 1.0 : nil)
                XCTAssertEqual(mark.checkTrim, reduced || phase == .success ? 1 : 0)
            }
        }
    }


    func testPlainOnTapControlNeverPends() {
        let phase = APSKActionPhaseState()
        XCTAssertTrue(phase.begin())
        XCTAssertTrue(phase.begin())
        XCTAssertEqual(phase.phase, .idle)
    }

    func testTouchUpPendsThenShowsBusyAfterTheBusyDelay() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        let started = Date()
        XCTAssertTrue(phase.begin())
        XCTAssertEqual(phase.phase, .pending)
        while phase.phase == .pending && Date().timeIntervalSince(started) < 1.0 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
        }
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertEqual(phase.phase, .busy)
        XCTAssertGreaterThanOrEqual(elapsed, 0.079)
        // The upper bound leaves room for a loaded CI host; the lane on the
        // reference mini gates the real timing (busy within 120 ms).
        XCTAssertLessThan(elapsed, 0.25)
    }

    func testSecondTapWhilePendingOrBusyIsDropped() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        XCTAssertTrue(phase.begin())
        XCTAssertFalse(phase.begin())
        pumpMainRunloop(0.15)
        XCTAssertEqual(phase.phase, .busy)
        XCTAssertFalse(phase.begin())
    }

    func testFastOutcomeNeverShowsBusy() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        XCTAssertTrue(phase.begin())
        phase.finish(.changed, message: nil)
        pumpMainRunloop(0.15)
        XCTAssertEqual(phase.phase, .idle)
    }

    func testSuccessHoldsThenReturnsToIdle() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        XCTAssertTrue(phase.begin())
        phase.finish(.success, message: "Saved")
        XCTAssertEqual(phase.phase, .success)
        pumpMainRunloop(1.1)
        XCTAssertEqual(phase.phase, .idle)
    }

    func testFailureShowsTheMessageAndTakesTapsAgain() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        XCTAssertTrue(phase.begin())
        phase.finish(.failure, message: "Could not save")
        XCTAssertEqual(phase.phase, .error)
        XCTAssertEqual(phase.message, "Could not save")
        XCTAssertTrue(phase.begin())
        XCTAssertEqual(phase.phase, .pending)
        XCTAssertNil(phase.message)
    }

    func testAnEarlierBusyTimerNeverChangesALaterAction() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        // Deliver the stale callback even if the real timer would cancel it.
        // The real delay is checked separately by the touch-up test.
        var deadlines = [() -> Void]()
        func schedule(_ delay: DispatchTimeInterval, _ body: @escaping () -> Void) {
            XCTAssertEqual(delay, APSKActionPhaseState.busyDelay)
            deadlines.append(body)
        }
        XCTAssertTrue(phase.begin(schedulingBusyWith: schedule))
        XCTAssertEqual(phase.phase, .pending)
        phase.finish(.changed, message: nil)
        XCTAssertEqual(phase.phase, .idle)
        XCTAssertTrue(phase.begin(schedulingBusyWith: schedule))
        guard deadlines.count == 2 else { return XCTFail("Expected two busy timers") }
        deadlines[0]()
        XCTAssertEqual(phase.phase, .pending)
        deadlines[1]()
        XCTAssertEqual(phase.phase, .busy)
    }

    func testAControlRenderedDuringAnActionShowsBusyThenTheOutcome() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        phase.resumeBusy()
        XCTAssertEqual(phase.phase, .busy)
        XCTAssertFalse(phase.begin())
        phase.finish(.failure, message: "Offline")
        XCTAssertEqual(phase.phase, .error)
    }

    func testProgressShowsOnlyWhileAnActionRuns() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        phase.report(progress: 0.5)
        XCTAssertNil(phase.progress)
        XCTAssertTrue(phase.begin())
        phase.report(progress: 1.7)
        XCTAssertEqual(phase.progress, 1.0)
        phase.finish(.success, message: nil)
        XCTAssertNil(phase.progress)
    }

    func testCEntryPointsReachButtonAndToggleStates() {
        let button = APSKButtonState()
        let buttonHandle = Unmanaged.passRetained(button).toOpaque()
        defer { Unmanaged<APSKButtonState>.fromOpaque(buttonHandle).release() }
        XCTAssertEqual(apskActionEnable(buttonHandle), 1)
        XCTAssertTrue(button.actionPhase.runsActions)
        XCTAssertTrue(button.actionPhase.begin())
        "Offline".withCString { apskActionFinish(buttonHandle, APSKActionOutcomeKind.failure.rawValue, $0) }
        XCTAssertEqual(apskActionPhase(buttonHandle), APSKActionPhaseKind.error.rawValue)
        XCTAssertTrue(button.actionPhase.begin())
        apskActionProgress(buttonHandle, 0.25)
        XCTAssertEqual(button.actionPhase.progress, 0.25)

        let toggle = BoolStorage(initial: false, token: 0)
        let toggleHandle = Unmanaged.passRetained(toggle).toOpaque()
        defer { Unmanaged<BoolStorage>.fromOpaque(toggleHandle).release() }
        XCTAssertEqual(apskActionEnable(toggleHandle), 1)
        XCTAssertEqual(apskActionPhase(toggleHandle), APSKActionPhaseKind.idle.rawValue)

        let label = APSKLabelState(text: "no phase")
        let labelHandle = Unmanaged.passRetained(label).toOpaque()
        defer { Unmanaged<APSKLabelState>.fromOpaque(labelHandle).release() }
        XCTAssertEqual(apskActionEnable(labelHandle), 0)
        XCTAssertEqual(apskActionPhase(labelHandle), -1)
    }
}
