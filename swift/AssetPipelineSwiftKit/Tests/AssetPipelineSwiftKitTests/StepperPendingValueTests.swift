// StepperPendingValueTests — the AppKit stepper keeps a value the app sets
// as pending and gives it to the NSStepper only when the control's own value
// matters. The shown text changes at once, and a person using the stepper
// right after the app set it steps from the app's value: a click, a held
// click, the arrow keys, VoiceOver's increment and decrement, focus, and the
// minimum, maximum and wrap.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

final class StepperPendingValueTests: XCTestCase {

    private final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    private var window: NSWindow?

    override func tearDown() {
        window?.contentView = nil
        window = nil
        super.tearDown()
    }

    private func makeStepper(value: Double = 5, minimum: Double = 0, maximum: Double = 99,
                             wraps: Bool = false) -> APSKAppKitStepperView {
        _ = NSApplication.shared
        let overrides = StepperOverrides()
        overrides.wraps = NSNumber(value: wraps)
        let view = APSKAppKitStepperFactory.make(label: "Guests", value: value, minimum: minimum, maximum: maximum,
                                                 overrides: overrides, actionToken: 0)
        let window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
                               styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
        content.wantsLayer = true
        window.contentView = content
        view.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: view.intrinsicContentSize)
        content.addSubview(view)
        content.layoutSubtreeIfNeeded()
        self.window = window
        return view
    }

    /// The value the NSStepper's cell itself holds, read past the pending
    /// value (a plain NSStepperCell read).
    private func controlValue(_ view: APSKAppKitStepperView) -> Double {
        guard let cell = view.stepper.cell else { return .nan }
        let read = class_getMethodImplementation(NSStepperCell.self, #selector(getter: NSCell.doubleValue))
        typealias Getter = @convention(c) (AnyObject, Selector) -> Double
        return unsafeBitCast(read, to: Getter.self)(cell, #selector(getter: NSCell.doubleValue))
    }

    private func arrowPoint(_ view: APSKAppKitStepperView, up: Bool) -> NSPoint {
        let stepper = view.stepper
        let bounds = stepper.bounds
        let upperY = stepper.isFlipped ? bounds.minY + bounds.height * 0.25 : bounds.maxY - bounds.height * 0.25
        let lowerY = stepper.isFlipped ? bounds.maxY - bounds.height * 0.25 : bounds.minY + bounds.height * 0.25
        return stepper.convert(NSPoint(x: bounds.midX, y: up ? upperY : lowerY), to: nil)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1,
                           pressure: type == .leftMouseDown ? 1 : 0)!
    }

    /// Clicks an arrow where the window's hit test sends a person's click;
    /// AppKit tracks the press until the mouse-up already queued.
    private func click(_ view: APSKAppKitStepperView, up: Bool) throws {
        let window = try XCTUnwrap(self.window)
        // A person's pointer reaches the stepper before it clicks: the live
        // control joins the window (APSKStepperFace).
        view.engageLiveStepper()
        let point = arrowPoint(view, up: up)
        let hit = window.contentView?.hitTest(window.contentView!.convert(point, from: nil))
        XCTAssertTrue(hit === view.stepper, "the click lands on the NSStepper itself (got \(String(describing: hit)))")
        NSApp.postEvent(mouse(.leftMouseUp, at: point), atStart: false)

        // A test window is never frontmost, so the window drops the press as
        // a click that activates; hand it to the control the hit test found.
        view.stepper.mouseDown(with: mouse(.leftMouseDown, at: point))
    }

    private func key(_ special: NSEvent.SpecialKey) -> NSEvent {
        let character = String(Character(UnicodeScalar(UInt32(special.rawValue))!))
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0,
                                context: nil, characters: character, charactersIgnoringModifiers: character,
                                isARepeat: false, keyCode: special == .upArrow ? 126 : 125)!
    }

    // MARK: - The app's value waits

    func testAnAppSetValueIsShownAtOnceAndWaitsForTheControl() {
        let view = makeStepper(value: 5)
        view.show(42)
        XCTAssertEqual(view.valueField.stringValue, "42", "the shown text changes at once")
        XCTAssertEqual(view.stepper.accessibilityValue() as? String, "42", "VoiceOver reads the shown text")
        XCTAssertEqual(view.stepper.pendingValue, 42)
        // Laying out and drawing the row does not hand the value over.
        window?.contentView?.layoutSubtreeIfNeeded()
        window?.contentView?.displayIfNeeded()
        CATransaction.flush()
        XCTAssertEqual(view.stepper.pendingValue, 42, "layout and drawing leave the value pending")
        XCTAssertEqual(controlValue(view), 5, "the NSStepper still holds its last value")
    }

    func testReadingTheValueHandsItToTheControl() {
        let view = makeStepper(value: 5)
        view.show(42)
        XCTAssertEqual(view.stepper.doubleValue, 42)
        XCTAssertNil(view.stepper.pendingValue)
        XCTAssertEqual(controlValue(view), 42)
        view.show(17)
        XCTAssertEqual(view.stepper.intValue, 17)
        XCTAssertEqual(controlValue(view), 17)
        view.show(23)
        XCTAssertEqual((view.stepper.objectValue as? NSNumber)?.doubleValue, 23)
        XCTAssertEqual(controlValue(view), 23)
        view.show(31)
        XCTAssertEqual(view.stepper.integerValue, 31)
        view.show(32)
        XCTAssertEqual(view.stepper.stringValue, "32")
    }

    func testSettingTheControlDirectlyDropsAnOlderPendingValue() {
        let view = makeStepper(value: 5)
        view.show(42)
        view.stepper.doubleValue = 7
        XCTAssertNil(view.stepper.pendingValue)
        XCTAssertEqual(view.stepper.doubleValue, 7)
    }

    // MARK: - A person uses it right after the app set it

    func testAClickRightAfterTheAppSetsTheValueStepsFromIt() throws {
        let view = makeStepper(value: 5)
        view.show(42)
        try click(view, up: true)
        XCTAssertEqual(view.stepper.doubleValue, 43)
        XCTAssertEqual(view.valueField.stringValue, "43")
        view.show(10)
        try click(view, up: false)
        XCTAssertEqual(view.stepper.doubleValue, 9)
        XCTAssertEqual(view.valueField.stringValue, "9")
    }

    /// A held press repeats the cell's step until the mouse-up: each repeat
    /// reads the cell's value and writes the next one. A test process cannot
    /// hold the press itself (AppKit ends the tracking as soon as it reads no
    /// mouse button down in hardware), so this drives the same read-and-step
    /// through the cell's increment action, with the app setting values
    /// between repeats as Crystal does from the stepper's callback.
    func testEveryRepeatedStepStartsFromTheAppsLatestValue() throws {
        let view = makeStepper(value: 5)
        let cell = try XCTUnwrap(view.stepper.cell)
        let increment = NSAccessibility.Action.increment.rawValue
        view.show(40)
        for expected in 41...44 {
            _ = cell.perform(NSSelectorFromString("accessibilityPerformAction:"), with: increment)
            XCTAssertEqual(view.stepper.doubleValue, Double(expected))
            XCTAssertEqual(view.valueField.stringValue, String(expected), "the shown text follows every repeat")
        }
        view.show(60)
        _ = cell.perform(NSSelectorFromString("accessibilityPerformAction:"), with: increment)
        XCTAssertEqual(view.stepper.doubleValue, 61, "the next repeat steps from the value the app set")
        XCTAssertEqual(view.valueField.stringValue, "61")
    }

    func testTheArrowKeysStepFromTheAppsValue() throws {
        let view = makeStepper(value: 5)
        let window = try XCTUnwrap(self.window)
        view.show(42)
        view.engageLiveStepper()
        XCTAssertTrue(window.makeFirstResponder(view.stepper))
        XCTAssertNil(view.stepper.pendingValue, "taking focus hands the value over")
        window.sendEvent(key(.upArrow))
        XCTAssertEqual(view.stepper.doubleValue, 43)
        XCTAssertEqual(view.valueField.stringValue, "43")
        // The app sets a value while the stepper has focus.
        view.show(20)
        window.sendEvent(key(.downArrow))
        XCTAssertEqual(view.stepper.doubleValue, 19)
        XCTAssertEqual(view.valueField.stringValue, "19")
    }

    func testVoiceOverIncrementAndDecrementStepFromTheAppsValue() throws {
        let view = makeStepper(value: 5)
        // VoiceOver's element is the cell (an incrementor); AppKit performs
        // its actions and reads its value through the cell's own methods.
        let cell = try XCTUnwrap(view.stepper.cell)
        XCTAssertEqual(cell.accessibilityRole(), .incrementor)
        view.show(42)
        _ = cell.perform(NSSelectorFromString("accessibilityPerformAction:"), with: NSAccessibility.Action.increment.rawValue)
        XCTAssertEqual(view.stepper.doubleValue, 43)
        XCTAssertEqual(view.valueField.stringValue, "43")
        XCTAssertEqual(view.stepper.accessibilityValue() as? String, "43")
        view.show(20)
        _ = cell.perform(NSSelectorFromString("accessibilityPerformAction:"), with: NSAccessibility.Action.decrement.rawValue)
        XCTAssertEqual(view.stepper.doubleValue, 19)
        XCTAssertEqual(view.valueField.stringValue, "19")
        // The control's own increment and decrement also start from the app's value.
        view.show(30)
        _ = view.stepper.accessibilityPerformIncrement()
        XCTAssertNil(view.stepper.pendingValue)
        XCTAssertEqual(controlValue(view), 30)
    }

    func testVoiceOverReadsTheAppsValueFromTheCell() throws {
        let view = makeStepper(value: 5)
        let cell = try XCTUnwrap(view.stepper.cell)
        view.show(42)
        let value = cell.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: NSAccessibility.Attribute.value.rawValue)?.takeUnretainedValue()
        XCTAssertEqual((value as? NSNumber)?.doubleValue, 42)
    }

    func testTakingFocusHandsTheValueToTheControl() {
        let view = makeStepper(value: 5)
        view.show(42)
        XCTAssertTrue(view.stepper.becomeFirstResponder())
        XCTAssertNil(view.stepper.pendingValue)
        XCTAssertEqual(controlValue(view), 42)
    }

    // MARK: - Minimum, maximum and wrap

    func testAClickAtTheAppsMaximumStaysThere() throws {
        let view = makeStepper(value: 5, maximum: 99)
        view.show(99)
        try click(view, up: true)
        XCTAssertEqual(view.stepper.doubleValue, 99)
        XCTAssertEqual(view.valueField.stringValue, "99")
    }

    func testAClickAtTheAppsMinimumStaysThere() throws {
        let view = makeStepper(value: 5, minimum: 0)
        view.show(0)
        try click(view, up: false)
        XCTAssertEqual(view.stepper.doubleValue, 0)
        XCTAssertEqual(view.valueField.stringValue, "0")
    }

    func testAWrappingStepperWrapsFromTheAppsValue() throws {
        let view = makeStepper(value: 5, minimum: 0, maximum: 9, wraps: true)
        view.show(9)
        try click(view, up: true)
        XCTAssertEqual(view.stepper.doubleValue, 0)
        XCTAssertEqual(view.valueField.stringValue, "0")
        view.show(0)
        try click(view, up: false)
        XCTAssertEqual(view.stepper.doubleValue, 9)
        XCTAssertEqual(view.valueField.stringValue, "9")
    }
}
#endif
