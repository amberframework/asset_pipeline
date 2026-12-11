// MachinedSwitchTests — the layer-drawn switch a `UI::Toggle` with a drawn
// `UI::ToggleAppearance` mounts on macOS (AppKitLeaves/AppKitMachinedSwitch
// .swift): fixed sizes, the knob at each end, right-to-left, the press on
// mouse-down, a click that flips only when it ends inside, a drag off that
// lets the press go, space, disabled, and the factory's choice.

#if os(macOS)
import AppKit
import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

private final class MachinedActionRecorder: NSObject {
    var count = 0
    @objc func fired(_ sender: Any?) { count += 1 }
}

private func machinedHost(_ view: NSView) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
                          styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 80))
    window.contentView = content
    view.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: view.intrinsicContentSize)
    content.addSubview(view)
    return window
}

private func machinedMouse(_ type: NSEvent.EventType, at point: NSPoint, in view: NSView) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: view.window?.windowNumber ?? 0,
                       context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
}

private let machinedColors = APSKMachinedSwitchColors(
    track: NSColor(srgbRed: 0.2, green: 0.2, blue: 0.2, alpha: 1),
    knob: NSColor(srgbRed: 0.9, green: 0.9, blue: 0.9, alpha: 1),
    on: NSColor(srgbRed: 0.1, green: 0.7, blue: 0.3, alpha: 1),
    lamp: NSColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1))

private func machinedSRGB(_ color: CGColor?) -> [CGFloat] {
    guard let color, let converted = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
          let components = converted.components else { return [] }
    return components.map { ($0 * 1000).rounded() / 1000 }
}

final class MachinedSwitchTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() {
        window?.orderOut(nil)
        window = nil
        super.tearDown()
    }

    private func makeSwitch(_ look: APSKMachinedSwitch.Appearance, isOn: Bool,
                            recorder: MachinedActionRecorder? = nil) -> APSKMachinedSwitch {
        let control = APSKMachinedSwitch(appearance: look, colors: machinedColors, isOn: isOn)
        control.reducesMotion = { true }
        if let recorder {
            control.target = recorder
            control.action = #selector(MachinedActionRecorder.fired(_:))
        }
        window = machinedHost(control)
        return control
    }

    func testEachLookHasItsFixedSize() {
        XCTAssertEqual(APSKMachinedSwitch.size(for: .pill), NSSize(width: 34, height: 20))
        XCTAssertEqual(APSKMachinedSwitch.size(for: .lampPill), NSSize(width: 50, height: 20))
        XCTAssertEqual(APSKMachinedSwitch.size(for: .rocker), NSSize(width: 40, height: 20))
        XCTAssertEqual(APSKMachinedSwitch.size(for: .slide), NSSize(width: 40, height: 20))
        XCTAssertEqual(makeSwitch(.pill, isOn: false).intrinsicContentSize, NSSize(width: 34, height: 20))
    }

    func testThePillKnobRestsAtEachEndAndTheTrackLightsWhileOn() {
        let off = makeSwitch(.pill, isOn: false)
        XCTAssertEqual(off.knobLayer.position.x, 10)
        XCTAssertEqual(machinedSRGB(off.trackLayer.backgroundColor), [0.2, 0.2, 0.2, 1])
        let on = makeSwitch(.pill, isOn: true)
        XCTAssertEqual(on.knobLayer.position.x, 24)
        XCTAssertEqual(machinedSRGB(on.trackLayer.backgroundColor), [0.1, 0.7, 0.3, 1])
    }

    func testTheKnobIsMirroredRightToLeft() {
        let control = makeSwitch(.pill, isOn: false)
        control.userInterfaceLayoutDirection = .rightToLeft
        XCTAssertEqual(control.knobCenter.x, 24)
    }

    func testTheLampPillLightsItsLampOnlyWhileOn() {
        let off = makeSwitch(.lampPill, isOn: false)
        XCTAssertNotEqual(machinedSRGB(off.lampLayer?.backgroundColor), [1, 0.8, 0, 1])
        let on = makeSwitch(.lampPill, isOn: true)
        XCTAssertEqual(machinedSRGB(on.lampLayer?.backgroundColor), [1, 0.8, 0, 1])
        XCTAssertNil(on.markLayer)
    }

    func testTheRockerMarksItsKnobOAndI() {
        let control = makeSwitch(.rocker, isOn: false)
        XCTAssertEqual(control.markLayer?.string as? String, "O")
        control.setSwitchState(true, motion: .none, reducesMotion: true)
        XCTAssertEqual(control.markLayer?.string as? String, "I")
        XCTAssertEqual(machinedSRGB(control.knobLayer.backgroundColor), [0.1, 0.7, 0.3, 1])
    }

    func testMouseDownShowsThePressAtOnce() {
        let control = makeSwitch(.pill, isOn: false)
        let resting = machinedSRGB(control.knobLayer.backgroundColor)
        control.mouseDown(with: machinedMouse(.leftMouseDown, at: NSPoint(x: 10, y: 10), in: control))
        XCTAssertTrue(control.isPressedDown)
        XCTAssertNotEqual(machinedSRGB(control.knobLayer.backgroundColor), resting)
    }

    func testAClickThatEndsInsideFlipsAndSendsTheAction() {
        let recorder = MachinedActionRecorder()
        let control = makeSwitch(.pill, isOn: false, recorder: recorder)
        control.mouseDown(with: machinedMouse(.leftMouseDown, at: NSPoint(x: 10, y: 10), in: control))
        control.mouseUp(with: machinedMouse(.leftMouseUp, at: NSPoint(x: 33, y: 19), in: control))
        XCTAssertTrue(control.isOn)
        XCTAssertFalse(control.isPressedDown)
        XCTAssertEqual(recorder.count, 1)
    }

    func testAClickThatEndsOneStepOutsideLeavesTheValue() {
        let recorder = MachinedActionRecorder()
        let control = makeSwitch(.pill, isOn: false, recorder: recorder)
        control.mouseDown(with: machinedMouse(.leftMouseDown, at: NSPoint(x: 10, y: 10), in: control))
        control.mouseUp(with: machinedMouse(.leftMouseUp, at: NSPoint(x: 35, y: 10), in: control))
        XCTAssertFalse(control.isOn)
        XCTAssertFalse(control.isPressedDown)
        XCTAssertEqual(recorder.count, 0)
    }

    func testDraggingOffLetsThePressGoAndBackOnShowsItAgain() {
        let control = makeSwitch(.pill, isOn: false)
        control.mouseDown(with: machinedMouse(.leftMouseDown, at: NSPoint(x: 10, y: 10), in: control))
        control.mouseDragged(with: machinedMouse(.leftMouseDragged, at: NSPoint(x: 60, y: 10), in: control))
        XCTAssertFalse(control.isPressedDown)
        control.mouseDragged(with: machinedMouse(.leftMouseDragged, at: NSPoint(x: 12, y: 10), in: control))
        XCTAssertTrue(control.isPressedDown)
    }

    func testSettingTheStateFromCrystalSendsNoAction() {
        let recorder = MachinedActionRecorder()
        let control = makeSwitch(.pill, isOn: false, recorder: recorder)
        control.setSwitchState(true, motion: .none, reducesMotion: true)
        control.setSwitchState(false, motion: .revert, reducesMotion: true)
        XCTAssertFalse(control.isOn)
        XCTAssertEqual(recorder.count, 0)
    }

    func testSpaceFlipsAndADisabledSwitchRefusesClicks() {
        let recorder = MachinedActionRecorder()
        let control = makeSwitch(.slide, isOn: false, recorder: recorder)
        control.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: 0, context: nil, characters: " ",
                                                charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!)
        XCTAssertTrue(control.isOn)
        control.isEnabled = false
        control.mouseDown(with: machinedMouse(.leftMouseDown, at: NSPoint(x: 10, y: 10), in: control))
        XCTAssertFalse(control.isPressedDown)
        XCTAssertFalse(control.accessibilityPerformPress())
        XCTAssertEqual(recorder.count, 1)
    }

    func testTheFactoryMountsTheMachinedSwitchOnlyForAKnownLook() {
        let machined = ToggleOverrides()
        machined.drawnAppearance = "lamp_pill"
        machined.minWidth = 50
        machined.maxWidth = 50
        XCTAssertTrue(APSKAppKitToggleFactory.supports(machined))
        let (view, _) = APSKAppKitToggleFactory.make(label: "", isOn: true, overrides: machined, actionToken: 0)
        XCTAssertTrue(view.control is APSKMachinedSwitch)

        let unknown = ToggleOverrides()
        unknown.drawnAppearance = "lamp_pillx"
        XCTAssertNil(APSKAppKitToggleFactory.machinedAppearance(unknown))
        let (native, _) = APSKAppKitToggleFactory.make(label: "", isOn: true, overrides: unknown, actionToken: 0)
        XCTAssertFalse(native.control is APSKMachinedSwitch)
    }
}
#endif
