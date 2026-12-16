import XCTest
import QuartzCore
import AppKit
@testable import AssetPipelineSwiftKit

/// A view's hover, press and preview looks (`APSKSurfaceInteraction`) and
/// the mouse-down relay (`APSKSurfaceInteractionRelay`). Views and layers
/// only; no window opens, and relay events are sent the way the monitor and
/// the notifications send them.
final class SurfaceInteractionTests: XCTestCase {
    private let resting = CGColor(gray: 0.2, alpha: 1)
    private let hovered = CGColor(gray: 0.4, alpha: 1)
    private let pressed = CGColor(gray: 0.6, alpha: 1)

    /// The sink look's content offset is zero under Reduce Motion, so the
    /// tests pin it off instead of reading the host Mac's setting.
    override func setUp() {
        super.setUp()
        APSKEffectEnvironment.reduceMotionOverride = false
    }

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        APSKSurfaceInteractionRelay.release()
        super.tearDown()
    }

    /// A 120 x 40 host view with three faces and a look, and a child view
    /// a click would hit.
    private func faced(feedback: APSKSurfaceInteraction.Feedback = .sink,
                       preview: APSKSurfaceInteraction.Phase? = nil) -> (host: NSView, child: NSView, look: APSKSurfaceInteraction) {
        let host = NSView(frame: CGRect(x: 0, y: 0, width: 120, height: 40))
        host.wantsLayer = true
        let child = NSView(frame: host.bounds)
        host.addSubview(child)
        let layer = host.layer!
        APSKSurfaceStyle.style(on: layer, face: .resting, creating: true)!.setFill(resting)
        APSKSurfaceStyle.style(on: layer, face: .hovered, creating: true)!.setFill(hovered)
        APSKSurfaceStyle.style(on: layer, face: .pressed, creating: true)!.setFill(pressed)
        let look = APSKSurfaceInteraction(feedback: feedback, previewPhase: preview, isDisabled: false)
        APSKEffectHost.attach(look, named: APSKSurfaceInteraction.effectName, to: layer)
        return (host, child, look)
    }

    func testHoveredAndPressedFacesStartHidden() {
        let (host, _, look) = faced()
        let layer = host.layer!
        XCTAssertFalse(APSKSurfaceStyle.style(on: layer, face: .resting, creating: false)!.surface.isHidden)
        XCTAssertTrue(APSKSurfaceStyle.style(on: layer, face: .hovered, creating: false)!.surface.isHidden)
        XCTAssertTrue(APSKSurfaceStyle.style(on: layer, face: .pressed, creating: false)!.surface.isHidden)
        XCTAssertEqual(look.shownFace, .resting)
    }

    func testAMouseDownOnAChildPressesTheNearestLookAndTheMouseUpReleasesIt() {
        let (host, child, look) = faced()
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: child))
        XCTAssertTrue(look.isRelayPressed)
        XCTAssertEqual(look.shownFace, .pressed)
        XCTAssertEqual(look.contentOffset, 1)
        XCTAssertTrue(APSKSurfaceInteractionRelay.pressedHost === host)
        APSKSurfaceInteractionRelay.receive(.mouseUp)
        XCTAssertFalse(look.isRelayPressed)
        XCTAssertEqual(look.shownFace, .resting)
        XCTAssertEqual(look.contentOffset, 0)
    }

    func testAButtonCheckReleasesAPressWhoseMouseUpATrackingLoopTook() {
        let (_, child, look) = faced()
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: child))
        APSKSurfaceInteractionRelay.receive(.buttonCheck(isPrimaryButtonDown: true))
        XCTAssertTrue(look.isRelayPressed, "the button is still held")
        APSKSurfaceInteractionRelay.receive(.buttonCheck(isPrimaryButtonDown: false))
        XCTAssertFalse(look.isRelayPressed)
        XCTAssertNil(APSKSurfaceInteractionRelay.pressed)
    }

    func testMenuTrackingAndResigningKeyReleaseThePress() {
        let (_, child, look) = faced()
        for event in [APSKSurfaceInteractionRelayEvent.menuTrackingBegan, .windowResignedKey] {
            APSKSurfaceInteractionRelay.receive(.mouseDown(hit: child))
            XCTAssertTrue(look.isRelayPressed)
            APSKSurfaceInteractionRelay.receive(event)
            XCTAssertFalse(look.isRelayPressed)
        }
    }

    func testDraggingOutRestsAndDraggingBackInPressesAgain() {
        let (host, child, look) = faced()
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: child))
        XCTAssertTrue(APSKSurfaceInteractionRelay.isInside(host, locationInWindow: CGPoint(x: 119, y: 39)))
        XCTAssertFalse(APSKSurfaceInteractionRelay.isInside(host, locationInWindow: CGPoint(x: 121, y: 20)))
        APSKSurfaceInteractionRelay.receive(.dragged(locationInWindow: CGPoint(x: 200, y: 20)))
        XCTAssertFalse(look.isRelayPressed)
        XCTAssertEqual(look.shownFace, .resting)
        APSKSurfaceInteractionRelay.receive(.dragged(locationInWindow: CGPoint(x: 60, y: 20)))
        XCTAssertTrue(look.isRelayPressed)
        XCTAssertEqual(look.shownFace, .pressed)
    }

    func testAMouseDownWithNoLookAboveItPressesNothing() {
        let (_, _, look) = faced()
        let elsewhere = NSView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: elsewhere))
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: nil))
        XCTAssertNil(APSKSurfaceInteractionRelay.pressed)
        XCTAssertFalse(look.isRelayPressed)
    }

    func testAControlThatReportsItsOwnPressIsLeftAlone() {
        let (host, _, look) = faced()
        let button = APSKAppKitButton(frame: host.bounds)
        host.addSubview(button)
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: button))
        XCTAssertNil(APSKSurfaceInteractionRelay.pressed)
        XCTAssertFalse(look.isRelayPressed)
    }

    func testDraggingOffAMachinedSwitchWithInteractionFeedbackReturnsToRest() throws {
        let overrides = ToggleOverrides()
        overrides.drawnAppearance = "pill"
        let (toggleView, state) = APSKAppKitToggleFactory.make(label: "Power", isOn: false, overrides: overrides, actionToken: 0)
        let machinedSwitch = try XCTUnwrap(toggleView.control as? APSKMachinedSwitch)
        machinedSwitch.reducesMotion = { true }

        // Deferred off-screen host window for coordinate conversion; never shown on screen.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.orderOut(nil) }
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 80))
        window.contentView = content
        toggleView.wantsLayer = true
        toggleView.frame = NSRect(origin: NSPoint(x: 10, y: 20), size: toggleView.intrinsicContentSize)
        content.addSubview(toggleView)
        content.layoutSubtreeIfNeeded()

        let layer = try XCTUnwrap(toggleView.layer)
        let look = APSKSurfaceInteraction(feedback: .sink, previewPhase: nil, isDisabled: false)
        APSKEffectHost.attach(look, named: APSKSurfaceInteraction.effectName, to: layer)
        state.actionPhase.effectStates.add(layer)

        try withExtendedLifetime(state) {
            func mouse(_ type: NSEvent.EventType, windowPoint: NSPoint) throws -> NSEvent {
                try XCTUnwrap(NSEvent.mouseEvent(
                    with: type,
                    location: windowPoint,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 0,
                    clickCount: 1,
                    pressure: type == .leftMouseDown ? 1 : 0
                ))
            }

            let insideSwitch = machinedSwitch.convert(NSPoint(x: machinedSwitch.bounds.midX, y: machinedSwitch.bounds.midY), to: nil)
            // A point over the toggle's label: outside the switch, still inside the toggle host.
            let offSwitchInsideToggle = toggleView.convert(NSPoint(x: 4, y: toggleView.bounds.midY), to: nil)
            XCTAssertTrue(APSKSurfaceInteractionRelay.isInside(toggleView, locationInWindow: offSwitchInsideToggle))
            XCTAssertFalse(machinedSwitch.bounds.contains(machinedSwitch.convert(offSwitchInsideToggle, from: nil)))

            // Mouse-down on the machined switch: relay leaves it alone; the switch reports its own press.
            APSKSurfaceInteractionRelay.receive(.mouseDown(hit: machinedSwitch))
            machinedSwitch.mouseDown(with: try mouse(.leftMouseDown, windowPoint: insideSwitch))
            XCTAssertNil(APSKSurfaceInteractionRelay.pressed)
            XCTAssertFalse(look.isRelayPressed)
            XCTAssertTrue(machinedSwitch.isPressedDown)
            XCTAssertEqual(look.shownPhase, .pressed)
            XCTAssertEqual(look.contentOffset, 1)

            // Dragging off the switch onto the label releases the switch's press and returns the look to rest.
            APSKSurfaceInteractionRelay.receive(.dragged(locationInWindow: offSwitchInsideToggle))
            machinedSwitch.mouseDragged(with: try mouse(.leftMouseDragged, windowPoint: offSwitchInsideToggle))
            XCTAssertFalse(machinedSwitch.isPressedDown)
            XCTAssertFalse(look.isRelayPressed)
            XCTAssertEqual(look.shownPhase, .rest)
            XCTAssertEqual(look.contentOffset, 0)

            // Dragging back onto the switch shows pressed again; releasing outside rests without flipping.
            APSKSurfaceInteractionRelay.receive(.dragged(locationInWindow: insideSwitch))
            machinedSwitch.mouseDragged(with: try mouse(.leftMouseDragged, windowPoint: insideSwitch))
            XCTAssertTrue(machinedSwitch.isPressedDown)
            XCTAssertEqual(look.shownPhase, .pressed)
            XCTAssertEqual(look.contentOffset, 1)

            let outsideToggle = NSPoint(x: 195, y: 75)
            APSKSurfaceInteractionRelay.receive(.dragged(locationInWindow: outsideToggle))
            machinedSwitch.mouseDragged(with: try mouse(.leftMouseDragged, windowPoint: outsideToggle))
            APSKSurfaceInteractionRelay.receive(.mouseUp)
            machinedSwitch.mouseUp(with: try mouse(.leftMouseUp, windowPoint: outsideToggle))
            XCTAssertFalse(machinedSwitch.isPressedDown)
            XCTAssertFalse(machinedSwitch.isOn)
            XCTAssertEqual(look.shownPhase, .rest)
            XCTAssertEqual(look.contentOffset, 0)
        }

        for appearance in [APSKMachinedSwitch.Appearance.pill, .lampPill, .rocker, .slide] {
            let probe = APSKMachinedSwitch(
                appearance: appearance,
                colors: APSKMachinedSwitchColors(track: .gray, knob: .white, on: .systemGreen, lamp: .systemYellow),
                isOn: false
            )
            XCTAssertTrue(APSKSurfaceInteractionRelay.reportsOwnPress(probe), "\(appearance) should report its own press")
        }
        XCTAssertFalse(APSKSurfaceInteractionRelay.reportsOwnPress(NSView()))
    }

    func testAnUpdateInPlaceKeepsThePressAndTheFaces() {
        let (host, child, look) = faced()
        let layer = host.layer!
        let counts = APSKSurfaceStyle.Face.allCases.map { APSKSurfaceStyle.style(on: layer, face: $0, creating: false)!.clearCount }
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: child))
        look.update(feedback: .edge, previewPhase: .hover, isDisabled: false)
        XCTAssertTrue(look.isRelayPressed)
        XCTAssertEqual(look.shownPhase, .hover)
        look.update(feedback: .edge, previewPhase: nil, isDisabled: false)
        XCTAssertEqual(look.shownFace, .pressed)
        XCTAssertEqual(APSKSurfaceStyle.Face.allCases.map { APSKSurfaceStyle.style(on: layer, face: $0, creating: false)!.clearCount }, counts)
    }

    func testADisabledControlRestsUnderAPress() {
        let (_, child, look) = faced()
        look.update(feedback: .sink, previewPhase: nil, isDisabled: true)
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: child))
        XCTAssertEqual(look.shownPhase, .rest)
        XCTAssertEqual(look.shownFace, .resting)
        look.update(feedback: .sink, previewPhase: nil, isDisabled: false)
        XCTAssertEqual(look.shownFace, .pressed)
    }
}
