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

/// A window whose key state a test sets.
private final class DrawnActivityWindow: NSWindow {
    var isKey = false
    override var isKeyWindow: Bool { isKey }
    override var isMainWindow: Bool { false }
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
    }

    func testDisabledOnTrackInAnActiveWindowFadesTheAccentByTheSystemsShare() {
        // An active window, so the on track draws the accent at full alpha
        // and only the disabled share can bring its alpha below 1.
        let control = APSKDrawnSwitch(isOn: true)
        control.isAppActive = { true }
        control.reducesMotion = { false }
        let host = DrawnActivityWindow(contentRect: NSRect(x: 0, y: 0, width: 120, height: 60), styleMask: [.borderless],
                                       backing: .buffered, defer: true)
        host.isReleasedWhenClosed = false
        host.isKey = true
        host.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 60))
        host.contentView?.addSubview(control)
        window = host
        control.appearance = NSAppearance(named: .aqua)
        let accent = NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1)
        control.tintColor = accent
        XCTAssertTrue(control.showsActiveLook)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor).last, 1, "enabled on: the opaque accent")
        control.isEnabled = false
        let scale = APSKDrawnSwitch.disabledAlphaScale(isOn: true, macOS26: APSKDrawnSwitch.drawsMacOS26Look)
        let expected = APSKDrawnSwitch.composite([
            accent.withAlphaComponent(scale), NSColor.black.withAlphaComponent(0.098 * scale),
            accent.withAlphaComponent(0.75 * scale),
        ])
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), srgb(expected.cgColor),
                       "disabled on: each layer at the system's share (a quarter on macOS 26, half on 27)")
    }

    func testTheDarkKnobDrawsTheSystemsWhiteForThisMacOS() {
        let control = makeSwitch(isOn: false)
        control.appearance = NSAppearance(named: .darkAqua)
        control.setSwitchState(true, motion: .none, reducesMotion: false)
        let alpha = APSKDrawnSwitch.knobAlpha(isDark: true, macOS26: APSKDrawnSwitch.drawsMacOS26Look)
        XCTAssertEqual(control.knobLayer.backgroundColor.map(srgb), [1, 1, 1, (alpha * 1000).rounded() / 1000],
                       "dark: white at 85 % on macOS 26, opaque on 27")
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
        XCTAssertNil(control.lensRimLayer.animation(forKey: "opacity"), "the lens shows at once on a press")
        control.mouseUp(with: drawnMouse(.leftMouseUp, at: center, in: control))
        XCTAssertFalse(control.isPressedDown)
        XCTAssertNotNil(control.lensRimLayer.animation(forKey: "opacity"), "and fades out on release")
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

    func testFocusRingFollowsTheTrack() throws {
        let control = makeSwitch(isOn: false)
        control.setFrameSize(NSSize(width: 74, height: 34)) // larger than the track
        control.needsLayout = true
        control.layoutSubtreeIfNeeded()
        XCTAssertEqual(control.trackFrame, CGRect(x: 10, y: 5, width: 54, height: 24))
        XCTAssertEqual(control.focusRingMaskBounds, control.trackFrame, "the ring hugs the track, not the view")
        XCTAssertEqual(control.focusRingType, .exterior)
        // The mask is the track's capsule: filled at its middle, clear at the
        // view's corner and just outside the capsule's rounded end.
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 74, pixelsHigh: 34, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.black.setFill()
        control.drawFocusRingMask()
        NSGraphicsContext.restoreGraphicsState()
        func alpha(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? 0 }
        XCTAssertGreaterThan(alpha(37, 17), 0.9, "the track's middle is in the mask")
        XCTAssertLessThan(alpha(1, 1), 0.1, "the view's corner is outside it")
        XCTAssertLessThan(alpha(11, 6), 0.1, "the capsule's rounded corner is outside it")
    }

    func testAQuickSecondPressShowsTheLensAtOnce() {
        let control = makeSwitch(isOn: false)
        let point = NSPoint(x: 27, y: 12)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: point, in: control))
        control.mouseUp(with: drawnMouse(.leftMouseUp, at: point, in: control))
        XCTAssertNotNil(control.lensRimLayer.animation(forKey: "opacity"), "the release fades the lens out")
        XCTAssertNil(control.lensTrackLayer.animation(forKey: "transform.scale"), "the lens track does not grow on release")
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: point, in: control))
        for layer in [control.lensRimLayer, control.pressFillLayer] {
            XCTAssertNil(layer.animation(forKey: "opacity"), "a press inside the release's fade shows the lens at once")
            XCTAssertEqual(layer.opacity, 1)
        }
        XCTAssertEqual(control.lensTrackLayer.opacity, 1)
    }

    func testAReleaseFadesEachLensLayerFromWhatItShows() throws {
        let control = makeSwitch(isOn: true)
        let point = NSPoint(x: 27, y: 12)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: point, in: control))
        // A click shorter than the fade-in: the track inside the lens is partway.
        control.lensTrackLayer.removeAnimation(forKey: "opacity")
        control.lensTrackLayer.opacity = 0.6
        control.mouseUp(with: drawnMouse(.leftMouseUp, at: point, in: control))
        let track = try XCTUnwrap(control.lensTrackLayer.animation(forKey: "opacity") as? CABasicAnimation)
        XCTAssertEqual(track.fromValue as? Float, 0.6, "the track fades out from where its fade-in reached")
        XCTAssertEqual(track.toValue as? Float, 0)
        let rim = try XCTUnwrap(control.lensRimLayer.animation(forKey: "opacity") as? CABasicAnimation)
        XCTAssertEqual(rim.fromValue as? Float, 1, "the rim fades out from full")
    }

    func testTheLensFillsWithTheTrackAsTheKnobsWhiteClears() throws {
        let control = makeSwitch(isOn: true)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 27, y: 12), in: control))
        XCTAssertNil(control.lensRimLayer.animation(forKey: "opacity"), "the lens itself shows at once")
        let fade = try XCTUnwrap(control.lensTrackLayer.animation(forKey: "opacity") as? CABasicAnimation,
                                 "the track inside the lens fades in, as the system lens's white gives way")
        XCTAssertEqual(fade.fromValue as? Float, 0)
        XCTAssertEqual(fade.toValue as? Float, 1)
        XCTAssertEqual(fade.duration, AssetPipelineMotion.durationFast, accuracy: 0.0001)
        XCTAssertEqual(control.lensTrackLayer.opacity, 1)
    }

    func testAScrollMoveLeavesTheLayersAlone() throws {
        let control = makeSwitch(isOn: false)
        let host = try XCTUnwrap(control.superview)
        let track = control.trackLayer.frame
        let knob = control.knobLayer.position
        // A row moving in a scrolled list: the switch's origin changes, its
        // size does not, and a layout pass runs.
        // Marks the layers so a placement pass would show: placing them
        // again sets the track's frame and the knob's position back.
        let marker = CGRect(x: 1, y: 1, width: 5, height: 5)
        control.trackLayer.frame = marker
        control.knobLayer.position = CGPoint(x: 1, y: 1)
        control.trackLayer.backgroundColor = NSColor.black.cgColor
        control.setFrameOrigin(NSPoint(x: 20, y: 44))
        control.needsLayout = true
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(control.trackLayer.frame, marker, "a move with the same size placed the layers again")
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 1, y: 1))
        // A size change does place them again.
        control.setFrameSize(NSSize(width: 60, height: 24))
        control.needsLayout = true
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(control.trackLayer.frame, CGRect(x: 3, y: 0, width: 54, height: 24))
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 21, y: 12))
        _ = (track, knob)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), [0, 0, 0, 1], "colors are not set again by a move")
        XCTAssertNil(control.knobLayer.animationKeys())
        XCTAssertFalse(control.hasPressLayers)
    }

    func testTheLensShowsTheTrackAtSevenTenthsAroundTheLens() {
        let control = makeSwitch(isOn: false)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 27, y: 12), in: control))
        XCTAssertTrue(control.lensTrackLayer.superlayer === control.contentLayer, "a layer of its own, above the rim")
        XCTAssertEqual(control.lensTrackLayer.bounds.size.width, 54 * 0.7, accuracy: 0.001)
        XCTAssertEqual(control.lensTrackLayer.bounds.size.height, 24 * 0.7, accuracy: 0.001)
        XCTAssertEqual(control.lensTrackLayer.position.x, 18 + (27 - 18) * 0.7, accuracy: 0.001, "pulled toward the knob")
        XCTAssertEqual(control.lensTrackLayer.position.y, 12, accuracy: 0.001)
        XCTAssertEqual(control.lensTrackLayer.opacity, 1)
        XCTAssertNotNil(control.lensTrackLayer.animation(forKey: "transform.scale"), "it grows with the lens")
        control.mouseUp(with: drawnMouse(.leftMouseUp, at: NSPoint(x: 27, y: 12), in: control))
        XCTAssertEqual(control.lensTrackLayer.opacity, 0)
        XCTAssertEqual(control.lensTrackLayer.position.x, 36 + (27 - 36) * 0.7, accuracy: 0.001, "and moves with the knob")
    }

    func testEveryLayerChangeShowsAtOnceWithoutATransactionOfItsOwn() {
        // A patch of a mounted screen sets every switch outside the run
        // loop's implicit transaction; an explicit begin/commit there went
        // to the render server once per switch. The layers instead answer no
        // implicit action for any key.
        let control = makeSwitch(isOn: false)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 27, y: 12), in: control))
        let layers = [control.contentLayer, control.trackLayer, control.knobShadowLayer, control.knobLayer,
                      control.pressFillLayer, control.lensRimLayer, control.lensTrackLayer]
        for layer in layers {
            // A layer never committed to a render context has no default
            // action, so ask the layer's delegate: it must end the search.
            for key in ["opacity", "backgroundColor", "bounds", "position", "cornerRadius", "shadowPath", "transform",
                        "onOrderIn", "onOrderOut", "sublayers", "borderColor", "shadowColor", "contents"] {
                XCTAssertTrue(layer.delegate?.action?(for: layer, forKey: key) is NSNull,
                              "\(layer.name ?? "layer") would take an implicit \(key) action")
            }
        }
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

    func testRightToLeftMirrorsTheKnob() {
        let control = makeSwitch(isOn: false)
        control.userInterfaceLayoutDirection = .rightToLeft
        control.needsLayout = true
        control.layoutSubtreeIfNeeded()
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 36, y: 12), "off sits at the leading (right) end")
        control.setSwitchState(true, motion: .none, reducesMotion: false)
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 18, y: 12))
    }

    func testAResizedSwitchPlacesItsLayersAgain() {
        let control = makeSwitch(isOn: false)
        control.setFrameSize(NSSize(width: 74, height: 34))
        control.needsLayout = true
        control.layoutSubtreeIfNeeded()
        XCTAssertEqual(control.trackLayer.frame, CGRect(x: 10, y: 5, width: 54, height: 24), "the track stays centered")
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 28, y: 17))
    }

    func testAnAppearanceChangeRecolorsThroughTheColorCache() {
        let control = makeSwitch(isOn: false)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), [0, 0, 0, 0.098])
        control.appearance = NSAppearance(named: .darkAqua)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), [1, 1, 1, 0.098], "set by the appearance change alone")
        control.appearance = NSAppearance(named: .aqua)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), [0, 0, 0, 0.098])
    }

    func testTheWindowsActiveLookRecolorsTheOnTrack() {
        let control = APSKDrawnSwitch(isOn: true)
        control.isAppActive = { true }
        let host = DrawnActivityWindow(contentRect: NSRect(x: 0, y: 0, width: 120, height: 60), styleMask: [.borderless],
                                       backing: .buffered, defer: true)
        host.isReleasedWhenClosed = false
        host.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 60))
        host.contentView?.addSubview(control)
        control.appearance = NSAppearance(named: .aqua)
        window = host
        let inactive = srgb(control.trackLayer.backgroundColor)
        XCTAssertEqual(inactive, [0, 0, 0, 0.14], "inactive on: the fill and 4.7 % more")
        host.isKey = true
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: host)
        let active = srgb(control.trackLayer.backgroundColor)
        XCTAssertEqual(active.last, 1, "active on: the opaque accent")
        XCTAssertNotEqual(active, inactive)
        control.isAppActive = { false }
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApplication.shared)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), inactive, "the app going inactive dims it again")
        control.isAppActive = { true }
        host.isKey = false
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: host)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), inactive)
    }

    func testAnAccentColorChangeRecolorsAMountedSwitch() {
        let control = makeSwitch(isOn: true)
        control.tintColor = .systemGreen
        let green = srgb(control.trackLayer.backgroundColor)
        control.trackLayer.backgroundColor = NSColor.black.cgColor // what an old accent would leave
        NotificationCenter.default.post(name: NSColor.systemColorsDidChangeNotification, object: nil)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), green, "the colors are set again")
    }

    func testLeavingTheWindowStopsFollowingIt() throws {
        let control = makeSwitch(isOn: true)
        let host = try XCTUnwrap(control.window)
        control.removeFromSuperview()
        control.trackLayer.backgroundColor = NSColor.black.cgColor
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: host)
        XCTAssertEqual(srgb(control.trackLayer.backgroundColor), [0, 0, 0, 1], "a removed switch no longer observes its old window")
    }

    func testDisablingAPressedSwitchEndsThePressWithoutAFlip() {
        let recorder = DrawnActionRecorder()
        let control = makeSwitch(isOn: false, recorder: recorder)
        control.mouseDown(with: drawnMouse(.leftMouseDown, at: NSPoint(x: 27, y: 12), in: control))
        XCTAssertTrue(control.isPressedDown)
        control.isEnabled = false
        XCTAssertFalse(control.isPressedDown)
        XCTAssertFalse(control.isShownOn)
        XCTAssertEqual(recorder.count, 0)
        XCTAssertEqual(control.lensRimLayer.opacity, 0)
    }

    func testFocusFollowsFullKeyboardAccessAndTheRefusal() {
        let control = makeSwitch(isOn: false)
        XCTAssertEqual(control.acceptsFirstResponder, NSApplication.shared.isFullKeyboardAccessEnabled)
        control.refusesFirstResponder = true
        XCTAssertFalse(control.acceptsFirstResponder)
        control.refusesFirstResponder = false
        control.isEnabled = false
        XCTAssertFalse(control.acceptsFirstResponder, "a disabled switch takes no focus")
    }

    func testPressLayersStayUnmadeUntilAPress() {
        let control = makeSwitch(isOn: false)
        control.setSwitchState(true, motion: .revert, reducesMotion: false)
        control.setSwitchState(false, motion: .flip, reducesMotion: true)
        control.isEnabled = false
        control.isEnabled = true
        control.appearance = NSAppearance(named: .darkAqua)
        control.setFrameSize(NSSize(width: 60, height: 30))
        control.layoutSubtreeIfNeeded()
        XCTAssertFalse(control.hasPressLayers)
    }
}
private func pumpDrawnRunloop(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
}

private final class DrawnStateRecordingEffect: APSKEffect {
    var receivedStates: [APSKEffectState] = []
    func attach(to layer: CALayer) {}
    func detach() {}
    func apply(state: APSKEffectState) { receivedStates.append(state) }
}

/// `UI::Toggle`'s default switch (the drawn one) inside the AppKit toggle:
/// the action-phase behaviors the system style's tests cover.
final class DrawnToggleTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() {
        window?.orderOut(nil)
        window = nil
        super.tearDown()
    }

    /// The toggle in a window, as a mounted screen holds it: a revert
    /// slides or cross-fades only on screen.
    private func makeToggle(isOn: Bool) throws -> (APSKAppKitToggleView, APSKAppKitToggleState, APSKDrawnSwitch) {
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: isOn, overrides: ToggleOverrides(), actionToken: 0)
        let control = try XCTUnwrap(view.control as? APSKDrawnSwitch)
        view.reducesMotion = { false }
        let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.borderless],
                            backing: .buffered, defer: true)
        host.isReleasedWhenClosed = false
        host.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
        view.translatesAutoresizingMaskIntoConstraints = true
        view.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: view.intrinsicContentSize)
        host.contentView?.addSubview(view)
        host.contentView?.layoutSubtreeIfNeeded()
        window = host
        XCTAssertNotNil(view.window)
        return (view, state, control)
    }

    func testAFlipWhileBusyIsPutBack() throws {
        let (view, state, control) = try makeToggle(isOn: false)
        state.actionPhase.runsActions = true
        control.flipAndSendAction()
        XCTAssertEqual(state.actionPhase.phase, .pending)
        XCTAssertTrue(control.isShownOn)
        control.flipAndSendAction()
        XCTAssertTrue(control.isShownOn, "a flip while pending is put back")
        _ = view
    }

    func testFailedActionSlidesTheSwitchBack() throws {
        let (view, state, control) = try makeToggle(isOn: false)
        state.actionPhase.runsActions = true
        control.flipAndSendAction()
        state.actionPhase.finish(.failure, message: "Could not save")
        control.knobLayer.removeAllAnimations()
        state.apskSetValueProgrammatically(false) // Crystal puts the old value back
        XCTAssertFalse(control.isShownOn)
        XCTAssertEqual(control.knobLayer.position, CGPoint(x: 18, y: 12))
        let slide = control.knobLayer.animation(forKey: "position") as? CABasicAnimation
        XCTAssertNotNil(slide, "the knob slides back instead of jumping")
        XCTAssertEqual(slide?.duration ?? 0, AssetPipelineMotion.durationSlow, accuracy: 0.001, "a revert takes the slow, smooth spring")
        XCTAssertTrue(try XCTUnwrap(view.switchWell).showsError)
    }

    func testFailedActionCrossFadesWithReduceMotion() throws {
        let (view, state, control) = try makeToggle(isOn: true)
        view.reducesMotion = { true }
        state.actionPhase.runsActions = true
        state.actionPhase.finish(.failure, message: "Could not save")
        state.apskSetValueProgrammatically(false)
        XCTAssertFalse(control.isShownOn)
        XCTAssertNil(control.knobLayer.animation(forKey: "position"))
        let fade = control.contentLayer.animation(forKey: kCATransition) as? CATransition
        XCTAssertEqual(fade?.type, .fade, "no cross-fade on the switch")
        XCTAssertEqual(fade?.duration ?? 0, 0.150, accuracy: 0.001)
        control.contentLayer.removeAllAnimations()
        state.apskSetValueProgrammatically(true)
        XCTAssertTrue(control.isShownOn)
        XCTAssertNil(control.contentLayer.animation(forKey: kCATransition), "a later set faded as a revert")
    }

    func testAFailureInsideTheBusyFloorSlidesBackWithTheError() throws {
        let (view, state, control) = try makeToggle(isOn: false)
        let effect = DrawnStateRecordingEffect()
        view.wantsLayer = true
        let layer = try XCTUnwrap(view.layer)
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        state.actionPhase.effectStates.add(layer)
        state.actionPhase.runsActions = true
        control.flipAndSendAction()
        let start = Date()
        while state.actionPhase.phase != .busy && Date().timeIntervalSince(start) < 1 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
        }
        pumpDrawnRunloop(0.05)
        state.actionPhase.finish(.failure, message: "Could not save")
        state.apskSetValueProgrammatically(false)
        XCTAssertEqual(state.actionPhase.phase, .busy)
        XCTAssertTrue(control.isShownOn, "the switch holds its value while busy is on screen")
        pumpDrawnRunloop(0.6)
        XCTAssertEqual(state.actionPhase.phase, .error)
        XCTAssertFalse(control.isShownOn)
        XCTAssertEqual(effect.receivedStates, [.pending, .busy, .error, .revert, .error])
    }
}
#endif
