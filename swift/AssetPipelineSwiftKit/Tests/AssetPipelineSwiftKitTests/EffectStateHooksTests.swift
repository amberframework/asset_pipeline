// EffectStateHooksTests — effect seam F2b: a control's state reaches the
// effects attached to it (StateCarriers.swift `APSKEffectStateObservers`,
// Effects/APSKEffectControlState.swift), hover through a tracking area,
// the busy floor and the token times in ActionPhase.swift, and the lane's
// state and motion listeners (Effects/APSKEffectStateAudit.swift).

import XCTest
import QuartzCore
#if canImport(AppKit)
import AppKit
#endif
@testable import AssetPipelineSwiftKit

/// An effect that records every state it is sent, in order.
private final class RecordingEffect: APSKEffect {
    var receivedStates: [APSKEffectState] = []
    func attach(to layer: CALayer) {}
    func detach() {}
    func apply(state: APSKEffectState) { receivedStates.append(state) }
}

private func pumpMainRunloop(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.002))
    }
}

private var recordedStates: [Int32] = []
private var recordedMotionSeconds: [Double] = []

final class EffectStateHooksTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // Full motion, whatever this Mac is set to (GitHub's Macs reduce it).
        APSKEffectEnvironment.reduceMotionOverride = false
    }

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        APSKEffectStateAudit.stateListener = nil
        APSKEffectStateAudit.motionListener = nil
        recordedStates = []
        recordedMotionSeconds = []
        super.tearDown()
    }

    func testFlagsResolveInTheGuidesOrder() {
        var state = APSKEffectControlState()
        XCTAssertEqual(state.resolvedState, .rest)
        state.isHovered = true
        XCTAssertEqual(state.resolvedState, .hover)
        state.isFocused = true
        XCTAssertEqual(state.resolvedState, .focus, "focus shows on top of hover")
        state.isPressed = true
        XCTAssertEqual(state.resolvedState, .pressed)
        state.actionPhase = .error
        XCTAssertEqual(state.resolvedState, .pressed, "a press clears the error look")
        state.isPressed = false
        XCTAssertEqual(state.resolvedState, .error)
        state.actionPhase = .success
        XCTAssertEqual(state.resolvedState, .success)
        state.isPressed = true
        XCTAssertEqual(state.resolvedState, .pressed, "a press during the success hold starts the next action")
        state.isPressed = false
        state.actionPhase = .pending
        XCTAssertEqual(state.resolvedState, .pending)
        state.actionPhase = .busy
        XCTAssertEqual(state.resolvedState, .busy)
        state.isDisabled = true
        XCTAssertEqual(state.resolvedState, .disabled)
    }

    func testTheActionPhaseReachesTheControlsEffects() {
        let layer = CALayer()
        let effect = RecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        phase.effectStates.add(layer)
        XCTAssertTrue(effect.receivedStates.isEmpty, "a control at rest sends nothing on add")
        XCTAssertTrue(phase.begin())
        phase.finish(.failure, message: "Offline")
        XCTAssertEqual(effect.receivedStates, [.pending, .error])
    }

    func testAnEffectAddedToABusyControlStartsBusy() {
        let layer = CALayer()
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        phase.resumeBusy()
        let first = RecordingEffect()
        APSKEffectHost.attach(first, named: "first", to: layer)
        phase.effectStates.add(layer)
        XCTAssertEqual(first.receivedStates, [.busy])
        let second = RecordingEffect()
        APSKEffectHost.attach(second, named: "second", to: layer)
        XCTAssertEqual(second.receivedStates, [.busy], "an effect attached later starts in the control's look")
    }

    func testAControlResumedInBusyShowsItsOutcomeAtOnce() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        phase.resumeBusy()
        // Let the pass end, so the commit observer the busy change armed runs.
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        phase.finish(.failure, message: "Offline")
        XCTAssertEqual(phase.phase, .error, "busy was on screen before the re-render, so no floor applies")
    }
    
    func testPressedFocusAndDisabledReachEveryObservingLayer() {
        let observers = APSKEffectStateObservers()
        let first = CALayer(), second = CALayer()
        let firstEffect = RecordingEffect(), secondEffect = RecordingEffect()
        APSKEffectHost.attach(firstEffect, named: "recording", to: first)
        APSKEffectHost.attach(secondEffect, named: "recording", to: second)
        observers.add(first)
        observers.add(second)
        observers.setPressed(true)
        observers.setPressed(false)
        observers.setFocused(true)
        observers.setDisabled(true)
        observers.setDisabled(false)
        let expected: [APSKEffectState] = [.pressed, .rest, .focus, .disabled, .focus]
        XCTAssertEqual(firstEffect.receivedStates, expected)
        XCTAssertEqual(secondEffect.receivedStates, expected)
    }

    func testARepeatedFlagSendsNothing() {
        let observers = APSKEffectStateObservers()
        let layer = CALayer()
        let effect = RecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        observers.add(layer)
        observers.setFocused(true)
        observers.setFocused(true)
        observers.setDisabled(false)
        XCTAssertEqual(effect.receivedStates, [.focus])
    }

    func testRevertIsSentOnceThenTheErrorHolds() {
        let layer = CALayer()
        let effect = RecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        phase.effectStates.add(layer)
        XCTAssertTrue(phase.begin())
        phase.finish(.failure, message: "Could not save")
        phase.effectStates.sendRevert()
        XCTAssertEqual(effect.receivedStates, [.pending, .error, .revert, .error])
    }

    func testTheButtonStateSeedsAndForwardsDisabled() {
        let state = APSKButtonState(isDisabled: true)
        let layer = CALayer()
        let effect = RecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        state.actionPhase.effectStates.add(layer)
        state.apskSetDisabled(false)
        XCTAssertEqual(effect.receivedStates, [.disabled, .rest])
    }

    func testObserveControlEntryPointRegistersTheLayerWithTheState() {
        let state = APSKButtonState()
        let handle = Unmanaged.passRetained(state).toOpaque()
        defer { apskStateRelease(handle) }
        let layer = CALayer()
        let effect = RecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        #if canImport(AppKit)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
        let viewPointer = Unmanaged.passUnretained(view).toOpaque()
        #else
        let viewPointer = Unmanaged.passUnretained(layer).toOpaque()
        #endif
        apskEffectObserveControl(viewPointer, Unmanaged.passUnretained(layer).toOpaque(), handle)
        XCTAssertEqual(state.actionPhase.effectStates.observerCount, 1)
        state.apskSetDisabled(true)
        XCTAssertEqual(apskEffectDeliveredState(Unmanaged.passUnretained(layer).toOpaque()), APSKEffectState.disabled.rawValue)
    }

    #if canImport(AppKit)
    func testHoverArrivesThroughOneTrackingAreaOnTheView() throws {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
        view.wantsLayer = true
        let layer = try XCTUnwrap(view.layer)
        let effect = RecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        let viewPointer = Unmanaged.passUnretained(view).toOpaque()
        let layerPointer = Unmanaged.passUnretained(layer).toOpaque()
        apskEffectObserveControl(viewPointer, layerPointer, nil)
        apskEffectObserveControl(viewPointer, layerPointer, nil)
        let areas = view.trackingAreas.filter { ($0.userInfo?[APSKEffectHoverTracker.userInfoKey] as? String) == APSKEffectHoverTracker.userInfoValue }
        XCTAssertEqual(areas.count, 1, "a second mount pass adds no second tracking area")
        let owner = try XCTUnwrap(areas.first?.owner as? NSResponder)
        let entered = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                                            windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        let exited = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
                                                           windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        owner.mouseEntered(with: entered)
        owner.mouseExited(with: exited)
        XCTAssertEqual(effect.receivedStates, [.hover, .rest])
    }
    #endif

    func testBusyStaysOnScreenForTheBusyFloor() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        XCTAssertTrue(phase.begin())
        var busyAt = Date()
        while phase.phase != .busy {
            busyAt = Date() // before busy starts, so a busy Mac cannot shorten the measured floor
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
        }
        phase.finish(.success, message: nil)
        XCTAssertEqual(phase.phase, .busy, "an outcome 0 ms into busy waits for the floor")
        while phase.phase == .busy && Date().timeIntervalSince(busyAt) < 1 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
        }
        XCTAssertEqual(phase.phase, .success)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(busyAt), 0.299)
    }

    func testAnOutcomeAfterTheFloorLandsAtOnce() {
        let phase = APSKActionPhaseState()
        phase.runsActions = true
        XCTAssertTrue(phase.begin())
        pumpMainRunloop(0.45)
        XCTAssertEqual(phase.phase, .busy)
        phase.finish(.failure, message: "Offline")
        XCTAssertEqual(phase.phase, .error)
    }

    func testTheTimesComeFromTheMotionTokens() {
        XCTAssertEqual(APSKActionPhaseState.busyDelay, .nanoseconds(80_000_000))
        XCTAssertEqual(APSKActionPhaseState.successHold, .nanoseconds(1_000_000_000))
        XCTAssertEqual(APSKActionPhaseState.busyMinimumHoldNanoseconds, 300_000_000)
    }

    func testTheListenersSeeEachStateAndTheMotionItStarts() {
        APSKEffectStateAudit.stateListener = { _, state in recordedStates.append(state) }
        APSKEffectStateAudit.motionListener = { _, _, seconds in recordedMotionSeconds.append(seconds) }
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 40, height: 20)
        APSKEffectHost.attach(APSKStateProbeEffect(), named: "state-probe", to: layer)
        let observers = APSKEffectStateObservers()
        observers.add(layer)
        observers.setFocused(true)
        XCTAssertEqual(recordedStates, [APSKEffectState.focus.rawValue])
        XCTAssertEqual(recordedMotionSeconds.count, 1)
        XCTAssertEqual(recordedMotionSeconds.first ?? 0, AssetPipelineMotion.durationFast, accuracy: 0.0001)
    }

    func testASpringsMotionEndsAtTheTokensSettleTime() {
        let smooth = AssetPipelineMotion.springSmooth
        let snappy = AssetPipelineMotion.springSnappy
        XCTAssertEqual(APSKEffectStateAudit.springSettleSeconds(mass: 1, stiffness: smooth.stiffness, damping: smooth.damping),
                       smooth.settleDuration, accuracy: 0.002)
        XCTAssertEqual(APSKEffectStateAudit.springSettleSeconds(mass: 1, stiffness: snappy.stiffness, damping: snappy.damping),
                       snappy.settleDuration, accuracy: 0.002)
    }

    func testTheRememberedSettleTimeIsTheComputedOne() {
        APSKEffectStateAudit.settleSecondsMemo = [:]
        let forms: [(Double, Double, Double)] = [
            (1, AssetPipelineMotion.springSmooth.stiffness, AssetPipelineMotion.springSmooth.damping),
            (1, AssetPipelineMotion.springSnappy.stiffness, AssetPipelineMotion.springSnappy.damping),
            (1, 1754.6, 72.1), (2, 300, 20), (1, 100, 20),
        ]
        for (mass, stiffness, damping) in forms {
            let computed = APSKEffectStateAudit.computeSpringSettleSeconds(mass: mass, stiffness: stiffness, damping: damping)
            let first = APSKEffectStateAudit.springSettleSeconds(mass: mass, stiffness: stiffness, damping: damping)
            let again = APSKEffectStateAudit.springSettleSeconds(mass: mass, stiffness: stiffness, damping: damping)
            XCTAssertEqual(first, computed, "the memo stores exactly the computed value")
            XCTAssertEqual(again, computed, "a remembered value is the computed value")
        }
        XCTAssertEqual(APSKEffectStateAudit.settleSecondsMemo.count, forms.count, "one entry per spring")
    }

    func testALoopIsNotAMotionWithAnEnd() {
        let loop = CABasicAnimation(keyPath: "opacity")
        loop.duration = 1.2
        loop.repeatCount = .infinity
        XCTAssertNil(APSKEffectStateAudit.motionSeconds(of: loop))
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.duration = 0.15
        fade.autoreverses = true
        XCTAssertEqual(APSKEffectStateAudit.motionSeconds(of: fade) ?? 0, 0.3, accuracy: 0.0001)
    }
}
