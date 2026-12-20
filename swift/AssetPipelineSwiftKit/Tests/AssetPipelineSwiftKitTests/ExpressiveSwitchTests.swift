// ExpressiveSwitchTests — the expressive switch (effect survey row 47,
// AppKitLeaves/AppKitExpressiveSwitch.swift): its resting and pressed
// geometry, the springs and curves each change adds (from the motion
// tokens), Reduce Motion, input and accessibility, and the toggle view's
// error well, revert and effect hooks with this switch mounted.

#if os(macOS)
import AppKit
import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

/// Counts the actions a control sends.
private final class ActionRecorder: NSObject {
    var count = 0
    @objc func fired(_ sender: Any?) { count += 1 }
}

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
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
}

/// A window (never shown) that gives *view* window coordinates.
private func host(_ view: NSView) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
                          styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
    window.contentView = content
    view.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: view.intrinsicContentSize)
    content.addSubview(view)
    content.layoutSubtreeIfNeeded()
    return window
}

/// A mouse event at *point* in *view*'s coordinates.
private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, in view: NSView) -> NSEvent {
    let location = view.convert(point, to: nil)
    return NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                              windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1,
                              pressure: type == .leftMouseDown ? 1 : 0)!
}

private func spaceKeyEvent() -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                     characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
}

final class ExpressiveSwitchTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() {
        window?.orderOut(nil)
        window = nil
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    /// A hosted switch with motion on, its action counted by *recorder*.
    private func makeSwitch(isOn: Bool, recorder: ActionRecorder? = nil) -> APSKExpressiveSwitch {
        let control = APSKExpressiveSwitch(isOn: isOn)
        control.reducesMotion = { false }
        if let recorder {
            control.target = recorder
            control.action = #selector(ActionRecorder.fired(_:))
        }
        window = host(control)
        return control
    }

    private func center(of control: NSView) -> NSPoint {
        NSPoint(x: control.bounds.midX, y: control.bounds.midY)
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

    // MARK: - Look

    func testRestingThumbSizesAndPlaces() {
        let off = APSKExpressiveSwitch(isOn: false)
        XCTAssertEqual(off.intrinsicContentSize, NSSize(width: 52, height: 32))
        XCTAssertEqual(off.thumbLayer.frame, CGRect(x: 16 - 8, y: 16 - 8, width: 16, height: 16))
        XCTAssertEqual(off.checkLayer.opacity, 0, "the off thumb shows no check mark")
        let on = APSKExpressiveSwitch(isOn: true)
        XCTAssertEqual(on.thumbLayer.frame, CGRect(x: 52 - 16 - 12, y: 16 - 12, width: 24, height: 24))
        XCTAssertEqual(on.thumbLayer.cornerRadius, 12)
        XCTAssertEqual(on.checkLayer.opacity, 1)
        XCTAssertEqual(on.checkLayer.lineWidth, 1.75)
        XCTAssertEqual(on.trackLayer.frame, CGRect(x: 0, y: 0, width: 52, height: 32))
        XCTAssertEqual(on.trackLayer.cornerRadius, 16, "the track is a capsule")
    }

    func testTrackAndThumbColorsFollowTheValueAndAppearance() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = NSAppearance(named: name)!
            let off = APSKExpressiveSwitch(isOn: false)
            off.appearance = appearance
            off.viewDidChangeEffectiveAppearance()
            let on = APSKExpressiveSwitch(isOn: true)
            on.appearance = appearance
            on.viewDidChangeEffectiveAppearance()
            var secondary: CGColor?, accent: CGColor?
            appearance.performAsCurrentDrawingAppearance {
                secondary = NSColor.secondaryLabelColor.cgColor
                accent = NSColor.controlAccentColor.cgColor
            }
            XCTAssertEqual(off.trackLayer.borderColor, secondary, name.rawValue)
            XCTAssertEqual(off.trackLayer.borderWidth, 2)
            XCTAssertEqual(off.trackLayer.backgroundColor?.alpha ?? 0, 0, "\(name.rawValue): the off track has no fill")
            XCTAssertEqual(off.thumbLayer.backgroundColor, secondary, name.rawValue)
            XCTAssertEqual(on.trackLayer.backgroundColor, accent, name.rawValue)
            XCTAssertEqual(on.trackLayer.borderColor, accent, "\(name.rawValue): the outline merges into the fill")
            XCTAssertEqual(on.thumbLayer.backgroundColor, NSColor.white.cgColor, name.rawValue)
            XCTAssertEqual(on.checkLayer.strokeColor, accent, name.rawValue)
        }
    }

    func testDisabledSwitchDrawsAtHalfOpacity() {
        let control = APSKExpressiveSwitch(isOn: true)
        control.isEnabled = false
        XCTAssertFalse(control.isEnabled)
        XCTAssertEqual(control.contentLayer.opacity, 0.5)
        control.isEnabled = true
        XCTAssertEqual(control.contentLayer.opacity, 1)
    }

    // MARK: - Press

    func testPressedThumbGrowsTo28AndStaysVisibleInsideTheTrack() {
        for isOn in [false, true] {
            let control = makeSwitch(isOn: isOn)
            let restingCenter = control.thumbLayer.position
            control.mouseDown(with: mouseEvent(.leftMouseDown, at: center(of: control), in: control))
            XCTAssertTrue(control.isPressedDown)
            XCTAssertEqual(control.thumbLayer.bounds.size, CGSize(width: 28, height: 28))
            XCTAssertEqual(control.thumbLayer.position, restingCenter, "the thumb grows where it is")
            XCTAssertEqual(control.thumbLayer.opacity, 1, "the knob is always visible while pressed")
            XCTAssertFalse(control.thumbLayer.isHidden)
            XCTAssertTrue(control.trackLayer.frame.contains(control.thumbLayer.frame), "the pressed thumb stays inside the track")
        }
    }

    func testPressInAddsTheInteractiveSpringInTheMouseDownTransaction() {
        let control = makeSwitch(isOn: false)
        XCTAssertNil(control.thumbLayer.animation(forKey: "bounds"))
        control.mouseDown(with: mouseEvent(.leftMouseDown, at: center(of: control), in: control))
        // No run-loop turn has passed: the spring and the model are both
        // already in place in the mouse-down's own transaction.
        XCTAssertEqual(control.thumbLayer.bounds.width, 28, "the model is already at 28")
        let grow = control.thumbLayer.animation(forKey: "bounds") as? CASpringAnimation
        assertSpring(grow, AssetPipelineMotion.springInteractive, "press-in")
        XCTAssertEqual((grow?.toValue as? NSValue)?.rectValue.width, 28)
        XCTAssertEqual((grow?.fromValue as? NSValue)?.rectValue.width, 16)
        assertSpring(control.thumbLayer.animation(forKey: "cornerRadius"), AssetPipelineMotion.springInteractive, "press-in radius")
        XCTAssertNil(control.thumbLayer.animation(forKey: "position"), "the press does not move the thumb")
        XCTAssertNil(control.trackLayer.animation(forKey: "backgroundColor"), "the press changes no color")
    }

    func testReleaseOutsideReturnsWithTheSnappySpringAndDoesNotFlip() {
        let recorder = ActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        control.mouseDown(with: mouseEvent(.leftMouseDown, at: center(of: control), in: control))
        control.mouseUp(with: mouseEvent(.leftMouseUp, at: NSPoint(x: control.bounds.maxX + 40, y: control.bounds.midY), in: control))
        XCTAssertFalse(control.isOn, "a mouse-up outside does not flip")
        XCTAssertEqual(recorder.count, 0)
        XCTAssertFalse(control.isPressedDown)
        XCTAssertEqual(control.thumbLayer.bounds.width, 16, "back to the resting size")
        assertSpring(control.thumbLayer.animation(forKey: "bounds"), AssetPipelineMotion.springSnappy, "release")
        XCTAssertNil(control.thumbLayer.animation(forKey: "position"))
    }

    // MARK: - Flip

    func testFlipTurnsOnTheCheckMarkAndTrackFillAndCallsTheActionOnce() {
        let recorder = ActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        control.mouseDown(with: mouseEvent(.leftMouseDown, at: center(of: control), in: control))
        control.mouseUp(with: mouseEvent(.leftMouseUp, at: center(of: control), in: control))
        XCTAssertTrue(control.isOn)
        XCTAssertEqual(recorder.count, 1)
        XCTAssertEqual(control.thumbLayer.bounds.width, 24)
        XCTAssertEqual(control.thumbLayer.position.x, 52 - 16)
        XCTAssertEqual(control.checkLayer.opacity, 1)
        assertSpring(control.thumbLayer.animation(forKey: "position"), AssetPipelineMotion.springSnappy, "flip position")
        let shrink = control.thumbLayer.animation(forKey: "bounds") as? CASpringAnimation
        assertSpring(shrink, AssetPipelineMotion.springSnappy, "flip size")
        XCTAssertEqual((shrink?.fromValue as? NSValue)?.rectValue.width, 28, "the flip starts from the pressed size")
        for key in ["backgroundColor", "borderColor"] {
            let fade = control.trackLayer.animation(forKey: key) as? CABasicAnimation
            XCTAssertNotNil(fade, "track \(key) fades")
            XCTAssertFalse(fade is CASpringAnimation)
            XCTAssertEqual(fade?.duration ?? 0, AssetPipelineMotion.durationFast, accuracy: 0.0001)
            XCTAssertEqual(fade?.timingFunction, AssetPipelineMotion.easeOut.timingFunction)
        }
        let draw = control.checkLayer.animation(forKey: "strokeEnd") as? CASpringAnimation
        assertSpring(draw, AssetPipelineMotion.springSmooth, "check mark draw-in")
        XCTAssertEqual(draw?.fromValue as? Int, 0)
        XCTAssertEqual(draw?.toValue as? Int, 1)
    }

    func testTurningOffFadesTheCheckMarkOut() {
        let control = makeSwitch(isOn: true)
        control.flipAndSendAction()
        XCTAssertFalse(control.isOn)
        XCTAssertEqual(control.checkLayer.opacity, 0)
        XCTAssertEqual(control.thumbLayer.bounds.width, 16)
        XCTAssertEqual(control.thumbLayer.position.x, 16)
        let fade = control.checkLayer.animation(forKey: "opacity") as? CABasicAnimation
        XCTAssertEqual(fade?.duration ?? 0, AssetPipelineMotion.durationFast, accuracy: 0.0001)
        XCTAssertEqual(fade?.timingFunction, AssetPipelineMotion.easeOut.timingFunction)
    }

    func testSpaceKeyFlipsAndSendsTheAction() {
        let recorder = ActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        control.keyDown(with: spaceKeyEvent())
        XCTAssertTrue(control.isOn)
        XCTAssertEqual(recorder.count, 1)
        assertSpring(control.thumbLayer.animation(forKey: "position"), AssetPipelineMotion.springSnappy, "space flip")
    }

    func testDisabledSwitchTakesNoPress() {
        let recorder = ActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        control.isEnabled = false
        control.mouseDown(with: mouseEvent(.leftMouseDown, at: center(of: control), in: control))
        control.mouseUp(with: mouseEvent(.leftMouseUp, at: center(of: control), in: control))
        control.keyDown(with: spaceKeyEvent())
        XCTAssertFalse(control.isOn)
        XCTAssertEqual(recorder.count, 0)
        XCTAssertFalse(control.accessibilityPerformPress())
    }

    func testProgrammaticSetJumpsWithNoAnimation() {
        let control = makeSwitch(isOn: false)
        control.setSwitchState(true, motion: .none, reducesMotion: false)
        XCTAssertTrue(control.isShownOn)
        XCTAssertEqual(control.thumbLayer.bounds.width, 24)
        XCTAssertNil(control.thumbLayer.animationKeys())
        XCTAssertNil(control.trackLayer.animationKeys())
        XCTAssertNil(control.checkLayer.animationKeys())
    }

    // MARK: - Revert and Reduce Motion

    func testRevertSlidesBackOnTheSmoothSpringHeldTo420Milliseconds() {
        let control = makeSwitch(isOn: true)
        control.setSwitchState(false, motion: .revert, reducesMotion: false)
        XCTAssertFalse(control.isOn)
        for key in ["position", "bounds", "cornerRadius"] {
            let slide = control.thumbLayer.animation(forKey: key)
            assertSpring(slide, AssetPipelineMotion.springSmooth, "revert \(key)")
            XCTAssertEqual(slide?.duration ?? 0, 0.42, accuracy: 0.0001, "revert \(key) duration")
        }
        XCTAssertEqual(control.trackLayer.backgroundColor?.alpha ?? 1, 0, "the track takes its old colors")
        XCTAssertNotNil(control.trackLayer.animation(forKey: "borderColor"))
    }

    func testReduceMotionGivesTheCrossFadeAndNoSpring() {
        let recorder = ActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        control.reducesMotion = { true }
        func assertCrossFade(_ text: String) {
            let fade = control.contentLayer.animation(forKey: kCATransition) as? CATransition
            XCTAssertEqual(fade?.type, .fade, text)
            XCTAssertEqual(fade?.duration ?? 0, 0.150, accuracy: 0.0001, text)
            for layer in [control.thumbLayer, control.trackLayer, control.checkLayer] as [CALayer] {
                XCTAssertFalse((layer.animationKeys() ?? []).contains { layer.animation(forKey: $0) is CASpringAnimation },
                               "\(text): a spring still runs")
            }
            control.contentLayer.removeAllAnimations()
        }
        control.mouseDown(with: mouseEvent(.leftMouseDown, at: center(of: control), in: control))
        XCTAssertEqual(control.thumbLayer.bounds.width, 28, "the pressed size still shows")
        assertCrossFade("press-in")
        control.mouseUp(with: mouseEvent(.leftMouseUp, at: center(of: control), in: control))
        XCTAssertTrue(control.isOn)
        XCTAssertEqual(recorder.count, 1)
        assertCrossFade("flip")
        control.setSwitchState(false, motion: .revert, reducesMotion: true)
        XCTAssertEqual(control.thumbLayer.position.x, 16)
        assertCrossFade("revert")
    }

    func testTheSwitchReadsTheEffectsReduceMotionSettingByDefault() {
        let control = APSKExpressiveSwitch(isOn: false)
        APSKEffectEnvironment.reduceMotionOverride = true
        XCTAssertTrue(control.reducesMotion())
        APSKEffectEnvironment.reduceMotionOverride = false
        XCTAssertFalse(control.reducesMotion())
    }

    // MARK: - Focus and accessibility

    func testFocusRingFollowsTheTrackCapsule() {
        let control = APSKExpressiveSwitch(isOn: false)
        control.frame = NSRect(origin: .zero, size: control.intrinsicContentSize)
        XCTAssertEqual(control.focusRingMaskBounds, NSRect(x: 0, y: 0, width: 52, height: 32))
        XCTAssertNotEqual(control.focusRingType, .none)
    }

    func testFocusAndPressReachTheEffectStates() {
        let observers = APSKEffectStateObservers()
        let layer = CALayer()
        let effect = RecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        observers.add(layer)
        let control = makeSwitch(isOn: false)
        control.effectStates = observers
        control.mouseDown(with: mouseEvent(.leftMouseDown, at: center(of: control), in: control))
        control.mouseUp(with: mouseEvent(.leftMouseUp, at: center(of: control), in: control))
        _ = control.becomeFirstResponder()
        _ = control.resignFirstResponder()
        XCTAssertEqual(effect.receivedStates, [.pressed, .rest, .focus, .rest])
    }

    func testAccessibilityIsASwitchWhosePressFlips() {
        let recorder = ActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        XCTAssertTrue(control.isAccessibilityElement())
        XCTAssertEqual(control.accessibilityRole(), .checkBox)
        XCTAssertEqual(control.accessibilitySubrole(), .switch)
        XCTAssertEqual(control.accessibilityValue() as? NSNumber, 0)
        XCTAssertTrue(control.accessibilityPerformPress())
        XCTAssertEqual(control.accessibilityValue() as? NSNumber, 1)
        XCTAssertEqual(recorder.count, 1)
    }

    // MARK: - In the toggle view

    private func expressiveOverrides() -> ToggleOverrides {
        let overrides = ToggleOverrides()
        overrides.toggleStyle = "expressive"
        return overrides
    }

    func testExpressiveStyleBuildsTheExpressiveSwitch() throws {
        XCTAssertTrue(APSKAppKitToggleFactory.supports(expressiveOverrides()))
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: true, overrides: expressiveOverrides(), actionToken: 0)
        let control = try XCTUnwrap(view.control as? APSKExpressiveSwitch)
        XCTAssertTrue(control.isOn)
        XCTAssertEqual(view.controlSize, NSSize(width: 52, height: 32))
        XCTAssertTrue(try XCTUnwrap(view.switchWell).switchControl === control, "the switch sits in the error well")
        XCTAssertNil(view.well, "there is no NSSwitch well")
        XCTAssertEqual(control.accessibilityLabel(), "Sync")
        XCTAssertTrue(control.target === view)
        state.apskSetValueProgrammatically(false)
        XCTAssertFalse(control.isOn)
        XCTAssertNil(control.thumbLayer.animationKeys(), "a set from the app jumps")
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(control.frame.size, NSSize(width: 52, height: 32))
    }

    func testTheSwitchFollowsTheToggleViewsReduceMotionSeam() throws {
        let (view, _) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: expressiveOverrides(), actionToken: 0)
        let control = try XCTUnwrap(view.control as? APSKExpressiveSwitch)
        view.reducesMotion = { true }
        XCTAssertTrue(control.reducesMotion())
        view.reducesMotion = { false }
        XCTAssertFalse(control.reducesMotion())
    }

    func testAFailedActionShowsTheErrorWellRevertsAndTellsTheEffects() throws {
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: expressiveOverrides(), actionToken: 0)
        view.reducesMotion = { false }
        window = host(view)
        let control = try XCTUnwrap(view.control as? APSKExpressiveSwitch)
        let well = try XCTUnwrap(view.switchWell)
        let layer = CALayer()
        let effect = RecordingEffect()
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        state.actionPhase.effectStates.add(layer)
        state.actionPhase.runsActions = true
        control.flipAndSendAction()
        XCTAssertTrue(control.isOn)
        XCTAssertEqual(state.actionPhase.phase, .pending, "the flip began the action")
        XCTAssertFalse(well.showsError)
        state.actionPhase.finish(.failure, message: "Could not save")
        XCTAssertTrue(well.showsError, "the error well shows")
        XCTAssertFalse(view.look.errorLine.isHidden, "the message shows underneath")
        state.apskSetValueProgrammatically(false) // Crystal puts the old value back
        XCTAssertFalse(control.isOn)
        XCTAssertEqual(control.thumbLayer.position.x, 16)
        let slide = control.thumbLayer.animation(forKey: "position")
        assertSpring(slide, AssetPipelineMotion.springSmooth, "revert in the toggle view")
        XCTAssertEqual(slide?.duration ?? 0, 0.42, accuracy: 0.0001)
        XCTAssertEqual(effect.receivedStates, [.pending, .error, .revert, .error])
        // A later value from the app is not a revert: it jumps.
        control.thumbLayer.removeAllAnimations()
        state.apskSetValueProgrammatically(true)
        XCTAssertNil(control.thumbLayer.animation(forKey: "position"))
        // The person flips again: the error color goes.
        control.flipAndSendAction()
        pumpMainRunloop(0.05)
        XCTAssertFalse(well.showsError)
    }

    func testAFailedActionCrossFadesWithReduceMotionInTheToggleView() throws {
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: true, overrides: expressiveOverrides(), actionToken: 0)
        view.reducesMotion = { true }
        window = host(view)
        let control = try XCTUnwrap(view.control as? APSKExpressiveSwitch)
        state.actionPhase.runsActions = true
        state.actionPhase.finish(.failure, message: "Could not save")
        state.apskSetValueProgrammatically(false)
        XCTAssertFalse(control.isOn)
        let fade = control.contentLayer.animation(forKey: kCATransition) as? CATransition
        XCTAssertEqual(fade?.duration ?? 0, 0.150, accuracy: 0.0001)
        XCTAssertNil(control.thumbLayer.animation(forKey: "position"), "no slide under Reduce Motion")
    }

    func testABusyToggleDisablesTheExpressiveSwitch() throws {
        let (view, _) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: expressiveOverrides(), actionToken: 0)
        let control = try XCTUnwrap(view.control as? APSKExpressiveSwitch)
        view.isDisabledByScreen = true
        XCTAssertFalse(control.isEnabled)
        XCTAssertEqual(control.contentLayer.opacity, 0.5)
        view.isDisabledByScreen = false
        XCTAssertTrue(control.isEnabled)
    }
}
#endif
