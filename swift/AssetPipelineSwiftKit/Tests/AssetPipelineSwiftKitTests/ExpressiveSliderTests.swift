// ExpressiveSliderTests — the expressive slider (effect survey row 62, C6c,
// AppKitLeaves/AppKitExpressiveSlider.swift): its resting geometry, the press
// narrow, the one-to-one drag, the release and step snap, focus, disabled,
// the revert after a failed action (spring, window, error color) and Reduce
// Motion, plus the C entry points the lane and the Crystal spec read.

#if os(macOS)
import AppKit
import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

private final class SliderActionRecorder: NSObject {
    var count = 0
    @objc func fired(_ sender: Any?) { count += 1 }
}

private final class SliderRecordingEffect: APSKEffect {
    var receivedStates: [APSKEffectState] = []
    func attach(to layer: CALayer) {}
    func detach() {}
    func apply(state: APSKEffectState) { receivedStates.append(state) }
}

private func hostSlider(_ view: NSView) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 120),
                          styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
    window.contentView = content
    view.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: view.intrinsicContentSize)
    content.addSubview(view)
    content.layoutSubtreeIfNeeded()
    view.layoutSubtreeIfNeeded()
    return window
}

private func sliderMouseEvent(_ type: NSEvent.EventType, atX x: CGFloat, in view: NSView) -> NSEvent {
    let location = view.convert(NSPoint(x: x, y: view.bounds.midY), to: nil)
    return NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                              windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1,
                              pressure: type == .leftMouseUp ? 0 : 1)!
}

/// Where a spring with mass 1 is at *time*, as a fraction of its way (by
/// stepping its equation; the springs here have no initial velocity).
private func springProgress(stiffness: Double, damping: Double, at time: Double) -> Double {
    var x = 0.0, velocity = 0.0
    let dt = 0.0001
    var t = 0.0
    while t < time {
        let acceleration = stiffness * (1 - x) - damping * velocity
        velocity += acceleration * dt
        x += velocity * dt
        t += dt
    }
    return x
}

final class ExpressiveSliderTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() {
        window?.orderOut(nil)
        window = nil
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    private func makeSlider(value: Double = 60, step: Double = 0, recorder: SliderActionRecorder? = nil) -> APSKExpressiveSlider {
        let slider = APSKExpressiveSlider(value: value, minimum: 0, maximum: 100, step: step)
        slider.reducesMotion = { false }
        if let recorder {
            slider.target = recorder
            slider.action = #selector(SliderActionRecorder.fired(_:))
        }
        window = hostSlider(slider)
        slider.layoutSubtreeIfNeeded()
        return slider
    }

    private func assertSpring(_ animation: CAAnimation?, _ spring: APSKMotionSpring, _ text: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        guard let animation = animation as? CASpringAnimation else {
            return XCTFail("\(text): no spring animation", file: file, line: line)
        }
        XCTAssertEqual(Double(animation.stiffness), spring.stiffness, accuracy: 0.01, "\(text): stiffness", file: file, line: line)
        XCTAssertEqual(Double(animation.damping), spring.damping, accuracy: 0.01, "\(text): damping", file: file, line: line)
        XCTAssertEqual(animation.mass, 1, file: file, line: line)
    }

    private func moveKeys(_ slider: APSKExpressiveSlider) -> [CAAnimation?] {
        [slider.handleLayer.animation(forKey: "position"), slider.activeTrack.animation(forKey: "path"),
         slider.inactiveTrack.animation(forKey: "path")]
    }

    // MARK: - Rest

    func testRestingGeometryMatchesTheMaterialSlider() {
        let slider = makeSlider(value: 60)
        XCTAssertEqual(slider.bounds.size, NSSize(width: 200, height: 44), "the frame keeps its size")
        let centerX = 2 + 0.6 * 196
        XCTAssertEqual(slider.handleLayer.position.x, centerX, accuracy: 0.001)
        XCTAssertEqual(slider.handleLayer.bounds.size, CGSize(width: 4, height: 44))
        XCTAssertEqual(slider.handleLayer.cornerRadius, 2)
        XCTAssertEqual(slider.handleLayer.name, "apsk.expressive-slider.handle")
        let active = slider.activeTrack.path!.boundingBoxOfPath
        XCTAssertEqual(active.minX, 0, accuracy: 0.001)
        XCTAssertEqual(active.maxX, centerX - 2 - 6, accuracy: 0.001, "6 points before the handle")
        XCTAssertEqual(active.height, 16, accuracy: 0.001)
        let inactive = slider.inactiveTrack.path!.boundingBoxOfPath
        XCTAssertEqual(inactive.minX, centerX + 2 + 6, accuracy: 0.001, "a 6-point gap after the handle")
        XCTAssertEqual(inactive.maxX, 200, accuracy: 0.001)
        XCTAssertEqual(slider.stopDot.frame.size, CGSize(width: 4, height: 4))
        XCTAssertEqual(slider.stopDot.frame.midX, 192, accuracy: 0.001, "the stop dot near the far end")
        XCTAssertEqual(slider.stopDot.opacity, 1)
        XCTAssertNil(slider.handleLayer.animationKeys())
    }

    func testTrackCornersAreEightOutsideAndTwoInside() {
        let path = APSKExpressiveSlider.trackPath(CGRect(x: 0, y: 0, width: 100, height: 16), leading: 8, trailing: 2)
        XCTAssertTrue(path.contains(CGPoint(x: 99.2, y: 0.8)), "the inner corner is nearly square")
        XCTAssertFalse(path.contains(CGPoint(x: 0.5, y: 0.5)), "the outer corner is round")
    }

    // MARK: - Press, drag and release

    func testPressNarrowsTheHandleOnTheInteractiveSpring() {
        let slider = makeSlider()
        slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: slider.handleLayer.position.x, in: slider))
        XCTAssertTrue(slider.isPressedDown)
        XCTAssertEqual(slider.handleLayer.bounds.width, 2)
        assertSpring(slider.handleLayer.animation(forKey: "bounds"), AssetPipelineMotion.springInteractive, "press narrow")
    }

    func testDragFollowsThePointerOneToOneWithNoAnimation() {
        let recorder = SliderActionRecorder()
        let slider = makeSlider(value: 60, recorder: recorder)
        slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: 120, in: slider))
        for x in stride(from: 120.0, through: 40.0, by: -10.0) {
            slider.mouseDragged(with: sliderMouseEvent(.leftMouseDragged, atX: CGFloat(x), in: slider))
            XCTAssertEqual(slider.handleLayer.position.x, CGFloat(x), accuracy: 0.001, "the handle is under the pointer")
            XCTAssertEqual(slider.activeTrack.path!.boundingBoxOfPath.maxX, CGFloat(x) - 8, accuracy: 0.001)
            XCTAssertEqual(slider.inactiveTrack.path!.boundingBoxOfPath.minX, CGFloat(x) + 8, accuracy: 0.001)
            for animation in moveKeys(slider) { XCTAssertNil(animation, "nothing curves the drag") }
        }
        XCTAssertEqual(recorder.count, 0, "no action while dragging")
    }

    func testReleaseWidensOnEaseOutAndSendsTheActionOnce() {
        let recorder = SliderActionRecorder()
        let slider = makeSlider(value: 60, recorder: recorder)
        slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: 120, in: slider))
        slider.mouseDragged(with: sliderMouseEvent(.leftMouseDragged, atX: 80, in: slider))
        slider.mouseUp(with: sliderMouseEvent(.leftMouseUp, atX: 80, in: slider))
        XCTAssertEqual(recorder.count, 1)
        XCTAssertFalse(slider.isPressedDown)
        XCTAssertEqual(slider.handleLayer.bounds.width, 4)
        let widen = slider.handleLayer.animation(forKey: "bounds") as? CABasicAnimation
        XCTAssertFalse(widen is CASpringAnimation)
        XCTAssertEqual(widen?.duration ?? 0, AssetPipelineMotion.durationFast, accuracy: 0.0001)
        XCTAssertEqual(widen?.timingFunction, AssetPipelineMotion.easeOut.timingFunction)
        XCTAssertNil(slider.handleLayer.animation(forKey: "position"), "a continuous slider stays where it was let go")
    }

    func testAPressAndReleaseInPlaceSendsNoAction() {
        let recorder = SliderActionRecorder()
        let slider = makeSlider(value: 60, recorder: recorder)
        let x = slider.handleLayer.position.x
        slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: x, in: slider))
        slider.mouseUp(with: sliderMouseEvent(.leftMouseUp, atX: x, in: slider))
        XCTAssertEqual(recorder.count, 0)
    }

    func testReleaseOntoAStepSnapsOnTheSnappySpring() {
        let slider = makeSlider(value: 60, step: 25)
        slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: 120, in: slider))
        slider.mouseDragged(with: sliderMouseEvent(.leftMouseDragged, atX: 2 + 0.3 * 196, in: slider))
        XCTAssertEqual(slider.value, 30, accuracy: 0.001, "the drag itself is not stepped")
        slider.mouseUp(with: sliderMouseEvent(.leftMouseUp, atX: 2 + 0.3 * 196, in: slider))
        XCTAssertEqual(slider.value, 25)
        XCTAssertEqual(slider.handleLayer.position.x, 2 + 0.25 * 196, accuracy: 0.001)
        for (index, animation) in moveKeys(slider).enumerated() {
            assertSpring(animation, AssetPipelineMotion.springSnappy, "snap \(index)")
        }
    }

    func testArrowKeysStepAndSendTheAction() {
        let recorder = SliderActionRecorder()
        let slider = makeSlider(value: 50, step: 10, recorder: recorder)
        slider.moveByOneStep(1)
        XCTAssertEqual(slider.value, 60)
        XCTAssertEqual(recorder.count, 1)
        assertSpring(slider.handleLayer.animation(forKey: "position"), AssetPipelineMotion.springSnappy, "key step")
    }

    // MARK: - Focus and disabled

    func testFocusRingGoesAroundTheHandleAndReachesTheEffects() {
        let slider = makeSlider(value: 60)
        let ring = slider.focusRingMaskBounds
        XCTAssertEqual(ring.midX, slider.handleLayer.position.x, accuracy: 0.001)
        XCTAssertEqual(ring.size, NSSize(width: 4, height: 44))
        XCTAssertEqual(slider.focusRingType, .exterior)
        let states = APSKEffectStateObservers()
        slider.effectStates = states
        slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: 100, in: slider))
        XCTAssertTrue(states.isPressed)
        slider.mouseUp(with: sliderMouseEvent(.leftMouseUp, atX: 100, in: slider))
        XCTAssertFalse(states.isPressed)
    }

    func testDisabledSliderDrawsAtHalfOpacityAndTakesNoPress() {
        let recorder = SliderActionRecorder()
        let slider = makeSlider(value: 60, recorder: recorder)
        slider.isEnabled = false
        XCTAssertEqual(slider.contentLayer.opacity, 0.5)
        slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: 40, in: slider))
        XCTAssertFalse(slider.isPressedDown)
        XCTAssertEqual(slider.value, 60)
        XCTAssertEqual(recorder.count, 0)
    }

func testDisablingMidDragPutsTheOldValueBack() {
    let recorder = SliderActionRecorder()
    let slider = makeSlider(value: 60, recorder: recorder)
    slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: 120, in: slider))
    slider.mouseDragged(with: sliderMouseEvent(.leftMouseDragged, atX: 40, in: slider))
    slider.isEnabled = false
    XCTAssertFalse(slider.isPressedDown)
    XCTAssertEqual(slider.value, 60, "the value from before the drag")
    XCTAssertEqual(slider.handleLayer.position.x, 2 + 0.6 * 196, accuracy: 0.001)
    XCTAssertEqual(recorder.count, 0)
}

// MARK: - Revert

    func testRevertSpringsBackOnTheSmoothSpringInsideTheSlowWindow() throws {
        let (view, state) = APSKExpressiveSliderFactory.make(value: 60, minimum: 0, maximum: 100, step: 0, label: "Volume",
                                                            name: "Volume", isDisabled: false, actionToken: 0, motion: .tokens)
        view.reducesMotion = { false }
        window = hostSlider(view)
        let slider = view.slider
        let layer = CALayer()
        let effect = SliderRecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        state.actionPhase.effectStates.add(layer)
        state.actionPhase.runsActions = true
        XCTAssertEqual(view.commitAsRelease(30), 1, "the release commits")
        XCTAssertEqual(state.actionPhase.phase, .pending)
        XCTAssertEqual(view.commitAsRelease(80), -1, "a running action refuses another change")
        state.actionPhase.finish(.failure, message: "Could not save the volume")
        XCTAssertTrue(slider.showsError, "the active track takes the error color")
        XCTAssertNotEqual(slider.activeTrack.fillColor, slider.handleLayer.backgroundColor, "the error color, not the accent")
        XCTAssertNotNil(slider.activeTrack.animation(forKey: "fillColor"))
        XCTAssertFalse(view.look.errorLine.isHidden, "the message shows under the slider")
        state.apskSetSliderValueProgrammatically(60) // Crystal puts the old value back
        XCTAssertEqual(slider.value, 60)
        XCTAssertEqual(slider.handleLayer.position.x, 2 + 0.6 * 196, accuracy: 0.001)
        let spring = AssetPipelineMotion.springSmooth
        for (index, animation) in moveKeys(slider).enumerated() {
            assertSpring(animation, spring, "revert \(index)")
            guard let animation = animation as? CASpringAnimation else { continue }
            // The spring keeps its own settling time and is played faster to
            // fit the duration-slow window: it ends settled, with no jump.
            let wholeSpring = APSKEffectSpring.animation(keyPath: "position", response: spring.response, dampingFraction: spring.dampingFraction)
            XCTAssertEqual(animation.duration, wholeSpring.duration, accuracy: 0.0001, "the whole spring")
            let windowSeconds = animation.duration / Double(animation.speed)
            XCTAssertEqual(windowSeconds, 0.42, accuracy: 0.0001, "held to duration-slow")
            XCTAssertGreaterThanOrEqual(windowSeconds, 0.3, "at least 300 ms of motion")
            XCTAssertLessThanOrEqual(windowSeconds, 0.5, "settled by 500 ms")
            // On the wall clock: still short of its place at 300 ms, and
            // within 0.1 % of it at the end of the window.
            let speed = Double(animation.speed)
            let at300 = springProgress(stiffness: spring.stiffness, damping: spring.damping, at: 0.3 * speed)
            XCTAssertLessThan(at300, 0.999, "revert \(index) still moving at 300 ms")
            let atEnd = springProgress(stiffness: spring.stiffness, damping: spring.damping, at: windowSeconds * speed)
            XCTAssertGreaterThan(atEnd, 0.999, "revert \(index) settled at the end of the window")
        }
        XCTAssertEqual(effect.receivedStates.suffix(2), [.revert, .error])
        // The next change clears the error color.
        XCTAssertEqual(view.commitAsRelease(40), 1)
        XCTAssertFalse(slider.showsError)
    }

    func testAppSetValueJumps() {
        let (view, state) = APSKExpressiveSliderFactory.make(value: 60, minimum: 0, maximum: 100, step: 0, label: "",
                                                            name: "", isDisabled: false, actionToken: 0, motion: .tokens)
        window = hostSlider(view)
        state.apskSetSliderValueProgrammatically(20)
        XCTAssertEqual(view.slider.value, 20)
        XCTAssertNil(view.slider.handleLayer.animation(forKey: "position"))
    }

    // MARK: - Reduce Motion

    func testReduceMotionGivesTheCrossFadeForPressSnapAndRevert() {
        let slider = makeSlider(value: 60, step: 25)
        slider.reducesMotion = { true }
        func assertCrossFade(_ text: String) {
            let fade = slider.contentLayer.animation(forKey: kCATransition) as? CATransition
            XCTAssertEqual(fade?.type, .fade, text)
            XCTAssertEqual(fade?.duration ?? 0, 0.150, accuracy: 0.0001, text)
            for layer in [slider.handleLayer, slider.activeTrack, slider.inactiveTrack] as [CALayer] {
                XCTAssertFalse((layer.animationKeys() ?? []).contains { layer.animation(forKey: $0) is CASpringAnimation },
                               "\(text): a spring still runs")
            }
            slider.contentLayer.removeAllAnimations()
        }
        slider.mouseDown(with: sliderMouseEvent(.leftMouseDown, atX: 120, in: slider))
        XCTAssertEqual(slider.handleLayer.bounds.width, 2, "the narrow handle still shows")
        assertCrossFade("press narrow")
        slider.mouseDragged(with: sliderMouseEvent(.leftMouseDragged, atX: 60, in: slider))
        slider.mouseUp(with: sliderMouseEvent(.leftMouseUp, atX: 60, in: slider))
        assertCrossFade("snap")
        slider.setValue(60, motion: .revert)
        assertCrossFade("revert")
    }

    // MARK: - C entry points

    func testEntryPointsCommitAndReadBack() {
        var statePointer: UnsafeMutableRawPointer?
        let viewPointer = "Volume".withCString { label in
            apskMakeExpressiveSlider(60, 0, 100, 0, label, nil, 0, 0,
                                     0.15, 0.86, 0.3, 0.85, 0.5, 1, 0.15, 0.42, 0.15,
                                     0, 0, 0.58, 1, 0.25, 0.1, 0.25, 1, &statePointer)
        }
        defer {
            Unmanaged<AnyObject>.fromOpaque(viewPointer).release()
            if let statePointer { Unmanaged<AnyObject>.fromOpaque(statePointer).release() }
        }
        let view = Unmanaged<APSKExpressiveSliderView>.fromOpaque(viewPointer).takeUnretainedValue()
        window = hostSlider(view)
        XCTAssertEqual(view.slider.motion, .tokens, "Crystal's timings arrive as passed")
        XCTAssertEqual(apskExpressiveSliderHandleWidth(viewPointer), 4)
        XCTAssertEqual(apskExpressiveSliderHandleModelX(viewPointer), 2 + 0.6 * 196, accuracy: 0.001)
        XCTAssertEqual(apskExpressiveSliderCommit(viewPointer, 25), 1)
        XCTAssertEqual(apskExpressiveSliderValue(viewPointer), 25)
        XCTAssertEqual(apskExpressiveSliderHandleModelX(viewPointer), 2 + 0.25 * 196, accuracy: 0.001)
        XCTAssertEqual(apskExpressiveSliderCommit(viewPointer, 25), -1, "the same value changes nothing")
        let other = NSView()
        let otherPointer = Unmanaged.passUnretained(other).toOpaque()
        XCTAssertEqual(apskExpressiveSliderCommit(otherPointer, 10), 0)
        XCTAssertEqual(apskExpressiveSliderHandleWidth(otherPointer), -1)
    }
}
#endif
