// DrawnSwitchTests — the drawn system-look switch (AppKitLeaves/
// AppKitDrawnSwitch.swift), UI::Toggle's default on macOS: its geometry and
// colors as read from the macOS 26 / 27 system switch, the pressed lens,
// click, drag, space, accessibility and Reduce Motion.

#if os(macOS)
import AppKit
import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

private final class DrawnActionRecorder: NSObject {
    var count = 0
    @objc func fired(_ sender: Any?) { count += 1 }
}

private func drawnHost(_ view: NSView) -> NSWindow {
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

private func drawnMouse(_ type: NSEvent.EventType, at point: NSPoint, in view: NSView) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: view.window?.windowNumber ?? 0,
                       context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
}

private func srgb(_ color: CGColor?) -> [CGFloat] {
    guard let color, let converted = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
          let components = converted.components else { return [] }
    return components.map { ($0 * 1000).rounded() / 1000 }
}

final class DrawnSwitchTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() {
        window?.orderOut(nil)
        window = nil
        super.tearDown()
    }

    private func makeSwitch(isOn: Bool, recorder: DrawnActionRecorder? = nil) -> APSKDrawnSwitch {
        let control = APSKDrawnSwitch(isOn: isOn)
        control.reducesMotion = { false }
        if let recorder {
            control.target = recorder
            control.action = #selector(DrawnActionRecorder.fired(_:))
        }
        window = drawnHost(control)
        control.appearance = NSAppearance(named: .aqua)
        return control
    }

    func testSizeAndRestingKnobMatchTheSystemSwitch() {
        let control = makeSwitch(isOn: false)
        XCTAssertEqual(control.intrinsicContentSize, NSSize(width: 54, height: 24))
        XCTAssertEqual(control.trackLayer.frame, CGRect(x: 0, y: 0, width: 54, height: 24))
        XCTAssertEqual(control.trackLayer.cornerRadius, 12)
        XCTAssertEqual(control.knobLayer.bounds.size, CGSize(width: 32, height: 20))
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 18, y: 12), "off: 2 points in from the leading end")
        control.setSwitchState(true, motion: .none, reducesMotion: false)
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 36, y: 12), "on: 2 points in from the trailing end")
        XCTAssertEqual(control.knobLayer.backgroundColor.map(srgb), [1, 1, 1, 1])
        XCTAssertEqual(control.knobLayer.shadowRadius, 2)
        XCTAssertEqual(control.knobShadowLayer.shadowRadius, 12)
    }

    func testTrackColorsStackAsTheSystemSwitchsLayers() {
        // Outside a window the switch draws the active look.
        let control = APSKDrawnSwitch(isOn: false)
        control.appearance = NSAppearance(named: .aqua)
        control.tintColor = NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), [0, 0, 0, 0.098], "off: the 9.8 % fill")
        control.setSwitchState(true, motion: .none, reducesMotion: false)
        // The accent, the fill over it, the accent at 75 % over both.
        let expected = APSKDrawnSwitch.composite([
            NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1), NSColor.black.withAlphaComponent(0.098),
            NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 0.75),
        ])
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), srgb(expected.cgColor))
        XCTAssertEqual(expected.alphaComponent, 1, accuracy: 0.0001)
        XCTAssertEqual(expected.greenComponent, 0.467, accuracy: 0.002)
        control.appearance = NSAppearance(named: .darkAqua)
        control.setSwitchState(false, motion: .none, reducesMotion: false)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), [1, 1, 1, 0.098], "dark off: white at 9.8 %")
    }

    func testAnInactiveWindowDrawsTheOnTrackWithoutTheAccent() {
        let control = makeSwitch(isOn: true)
        XCTAssertFalse(control.showsActiveLook, "the test window is never main or key")
        let expected = APSKDrawnSwitch.composite([NSColor.black.withAlphaComponent(0.098), NSColor.black.withAlphaComponent(0.047)])
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), srgb(expected.cgColor))
    }

    func testDisabledHalvesEachTrackColorAndKeepsTheKnob() {
        let control = makeSwitch(isOn: false)
        control.isEnabled = false
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), [0, 0, 0, 0.049])
        XCTAssertEqual(control.trackLayer.opacity, 1)
        XCTAssertEqual(control.knobLayer.opacity, 1)
        control.setSwitchState(true, motion: .none, reducesMotion: false)
        XCTAssertLessThan(srgb(control.trackLayer.backgroundColor).last ?? 1, 1, "a disabled on track lets the background through")
    }

    func testPressLiftsTheKnobIntoTheLensAndAClickFlipsOnce() {
        let recorder = DrawnActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        let center = NSPoint(x: control.bounds.midX, y: control.bounds.midY)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: center, in: control))
        XCTAssertTrue(control.isPressedDown)
        XCTAssertEqual(control.knobLayer.bounds.size, CGSize(width: 50, height: 31), "the lens is 50 x 31")
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 18, y: 12), "it lifts where the knob rests")
        XCTAssertEqual(control.lensRimLayer.opacity, 1)
        XCTAssertEqual(control.pressFillLayer.opacity, 1)
        XCTAssertNotNil(control.knobLayer.animation(forKey: "bounds"), "the lift moves")
        control.mouseUp(with: drawnMouse(.leftMouseUp, at: center, in: control))
        XCTAssertFalse(control.isPressedDown)
        XCTAssertTrue(control.isShownOn)
        XCTAssertEqual(recorder.count, 1)
        XCTAssertEqual(control.knobLayer.bounds.size, CGSize(width: 32, height: 20))
        XCTAssertEqual(control.lensRimLayer.opacity, 0)
    }

    func testReleaseOutsideDoesNotFlip() {
        let recorder = DrawnActionRecorder()
        let control = makeSwitch(isOn: true, recorder: recorder)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 27, y: 12), in: control))
        control.mouseUp(with: drawnMouse(.leftMouseUp, at: NSPoint(x: 200, y: 60), in: control))
        XCTAssertTrue(control.isShownOn)
        XCTAssertEqual(recorder.count, 0)
    }

    func testADragLeavesTheSwitchOnTheSideTheKnobIsNearer() {
        let recorder = DrawnActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 18, y: 12), in: control))
        control.mouseDragged(with: drawnMouse(.leftMouseDragged, at: NSPoint(x: 30, y: 12), in: control))
        XCTAssertEqual(control.knobLayer.position.x, 30, "the lifted knob follows the pointer")
        control.mouseDragged(with: drawnMouse(.leftMouseDragged, at: NSPoint(x: 80, y: 12), in: control))
        XCTAssertEqual(control.knobLayer.position.x, 36, "and stops at the trailing end")
        control.mouseUp(with: drawnMouse(.leftMouseUp, at: NSPoint(x: 80, y: 12), in: control))
        XCTAssertTrue(control.isShownOn)
        XCTAssertEqual(recorder.count, 1)
        // A drag back past the middle and a little forward again ends off.
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 36, y: 12), in: control))
        control.mouseDragged(with: drawnMouse(.leftMouseDragged, at: NSPoint(x: 10, y: 12), in: control))
        control.mouseDragged(with: drawnMouse(.leftMouseDragged, at: NSPoint(x: 14, y: 12), in: control))
        control.mouseUp(with: drawnMouse(.leftMouseUp, at: NSPoint(x: 14, y: 12), in: control))
        XCTAssertFalse(control.isShownOn)
        XCTAssertEqual(recorder.count, 2)
    }

    func testSpaceFlipsAndADisabledSwitchTakesNoInput() {
        let recorder = DrawnActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        control.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                               context: nil, characters: " ", charactersIgnoringModifiers: " ",
                                               isARepeat: false, keyCode: 49)!)
        XCTAssertTrue(control.isShownOn)
        XCTAssertEqual(recorder.count, 1)
        control.isEnabled = false
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 27, y: 12), in: control))
        XCTAssertFalse(control.isPressedDown)
        XCTAssertFalse(control.accessibilityPerformPress())
        XCTAssertEqual(recorder.count, 1)
    }

    func testAccessibilityReadsAsTheSystemSwitch() {
        let recorder = DrawnActionRecorder()
        let control = makeSwitch(isOn: true, recorder: recorder)
        XCTAssertTrue(control.isAccessibilityElement())
        XCTAssertEqual(control.accessibilityRole(), .button, "AXButton, as NSSwitch on macOS 26 and 27")
        XCTAssertEqual(control.accessibilitySubrole(), .switch)
        XCTAssertEqual(control.accessibilityValue() as? NSNumber, 1)
        XCTAssertTrue(control.accessibilityPerformPress())
        XCTAssertEqual(control.accessibilityValue() as? NSNumber, 0)
        XCTAssertEqual(recorder.count, 1)
    }

    func testReduceMotionCrossFadesWithNoSpring() {
        let control = makeSwitch(isOn: false)
        control.reducesMotion = { true }
        control.flipAndSendAction()
        XCTAssertNil(control.knobLayer.animation(forKey: "position"))
        XCTAssertNotNil(control.contentLayer.animation(forKey: kCATransition))
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 36, y: 12))
    }

    func testAFlipSlidesOnASpringAndAJumpDoesNot() {
        let control = makeSwitch(isOn: false)
        control.flipAndSendAction()
        XCTAssertNotNil(control.knobLayer.animation(forKey: "position"))
        control.setSwitchState(false, motion: .none, reducesMotion: false)
        XCTAssertNil(control.knobLayer.animation(forKey: "position"))
    }

    func testFocusRingFollowsTheTrack() {
        let control = makeSwitch(isOn: false)
        XCTAssertEqual(control.focusRingMaskBounds, control.trackFrame)
        XCTAssertEqual(control.focusRingType, .exterior)
    }

    func testNothingRedrawsTheSwitchWhileItScrolls() {
        let control = makeSwitch(isOn: false)
        XCTAssertEqual(control.layerContentsRedrawPolicy, .never, "layers only: a visible-rect change marks nothing for display")
        XCTAssertTrue(control.wantsUpdateLayer)
    }

    func testPressLayersAreMadeAtTheFirstPress() {
        let control = makeSwitch(isOn: false)
        XCTAssertFalse(control.hasPressLayers, "a resting switch holds the track and knob layers only")
        control.setSwitchState(true, motion: .flip, reducesMotion: false)
        XCTAssertFalse(control.hasPressLayers, "a value change needs no press layers")
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 27, y: 12), in: control))
        XCTAssertTrue(control.hasPressLayers)
        XCTAssertEqual(control.lensRimLayer.opacity, 1)
    }

    func testMacOS26AndMacOS27Looks() {
        XCTAssertEqual(APSKDrawnSwitch.disabledAlphaScale(isOn: true, macOS26: true), 0.25, "macOS 26: on and disabled at a quarter")
        XCTAssertEqual(APSKDrawnSwitch.disabledAlphaScale(isOn: false, macOS26: true), 0.5)
        XCTAssertEqual(APSKDrawnSwitch.disabledAlphaScale(isOn: true, macOS26: false), 0.5, "macOS 27: half either way")
        XCTAssertEqual(APSKDrawnSwitch.knobAlpha(isDark: true, macOS26: true), 0.85, "macOS 26 dark: white at 85 %")
        XCTAssertEqual(APSKDrawnSwitch.knobAlpha(isDark: false, macOS26: true), 1)
        XCTAssertEqual(APSKDrawnSwitch.knobAlpha(isDark: true, macOS26: false), 1)
    }
}
#endif
