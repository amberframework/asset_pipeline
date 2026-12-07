// StepperFaceTests — an idle AppKit stepper shows a picture of a real
// NSStepper and keeps the live control (and, on macOS 27, its private
// SwiftUI host) out of the window until a person reaches for it. The
// picture matches the live control pixel for pixel; patches leave the live
// controls untouched; the first click steps; VoiceOver always finds one
// incrementor per stepper; Tab and the arrow keys reach the live control.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

private func pumpMainRunloop(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
}

private final class FrontmostTestApplication: NSApplication {
    override var isActive: Bool { true }
}

private final class FaceTestWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

/// Counts the stepper's action and passes it on to the stepper view.
private final class ActionCounter: NSObject {
    let view: APSKAppKitStepperView
    var count = 0
    init(_ view: APSKAppKitStepperView) { self.view = view }
    @objc func stepped(_ sender: Any?) {
        count += 1
        view.stepped(sender)
    }
}

final class StepperFaceTests: XCTestCase {

    private var windows: [NSWindow] = []

    override func tearDown() {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
        super.tearDown()
    }

    private func makeStepper(_ label: String = "Guests", value: Double = 5) -> APSKAppKitStepperView {
        _ = NSApplication.shared
        return APSKAppKitStepperFactory.make(label: label, value: value, minimum: 0, maximum: 99,
                                             overrides: StepperOverrides(), actionToken: 0)
    }

    /// A borderless window on the far side of the screen from the pointer,
    /// so no stepper sees the pointer arrive.
    private func makeWindow(size: NSSize, appearance: NSAppearance.Name = .aqua, onScreen: Bool = true) -> (NSWindow, NSView) {
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pointer = NSEvent.mouseLocation
        let x = pointer.x < screen.midX ? screen.maxX - size.width - 40 : screen.minX + 40
        let y = pointer.y < screen.midY ? screen.maxY - size.height - 60 : screen.minY + 40
        let window = FaceTestWindow(contentRect: NSRect(origin: NSPoint(x: x, y: y), size: size),
                                    styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        window.contentView = content
        if onScreen { window.orderFrontRegardless() }
        windows.append(window)
        return (window, content)
    }

    private func place(_ view: APSKAppKitStepperView, at origin: NSPoint, in content: NSView) {
        view.frame = NSRect(origin: origin, size: view.intrinsicContentSize)
        content.addSubview(view)
    }

    // MARK: - (a) The picture is the live control's look

    func testAnIdleStepperLooksExactlyLikeTheLiveControl() throws {
        let capture = try XCTUnwrap(windowServerCapture(), "CGWindowListCreateImage is not available")
        try requireCompositedScreen(capture)
        let app = NSApplication.shared
        if !(app is FrontmostTestApplication), let original = object_getClass(app) {
            object_setClass(app, FrontmostTestApplication.self)
            addTeardownBlock { object_setClass(app, original) }
        }
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let (window, content) = makeWindow(size: NSSize(width: 240, height: 120), appearance: appearance)
            let view = makeStepper()
            place(view, at: NSPoint(x: 20, y: 20), in: content)
            content.layoutSubtreeIfNeeded()
            pumpMainRunloop(0.5)
            XCTAssertNil(view.stepper.superview, "\(appearance.rawValue): the idle stepper's control is out of the window")
            XCTAssertNotNil(view.face.layer?.contents, "\(appearance.rawValue): the idle stepper shows its picture")
            let faceRect = view.face.convert(view.face.bounds, to: nil)
            // A stock NSStepper 50 points above, at the same pixel phase.
            let stock = NSStepper(frame: faceRect.offsetBy(dx: 0, dy: 50))
            stock.controlSize = view.stepper.controlSize
            stock.minValue = 0; stock.maxValue = 99; stock.doubleValue = 5
            content.addSubview(stock)
            pumpMainRunloop(0.5)
            let idleShot = try XCTUnwrap(capture(window))
            saveCapture(idleShot, named: "stepper_face_idle_\(appearance.rawValue)")

            view.keepsLiveStepper = true
            view.engageLiveStepper()
            pumpMainRunloop(0.5)
            let liveShot = try XCTUnwrap(capture(window))
            saveCapture(liveShot, named: "stepper_face_live_\(appearance.rawValue)")

            let idle = NSBitmapImageRep(cgImage: idleShot), live = NSBitmapImageRep(cgImage: liveShot)
            let scale = CGFloat(idle.pixelsWide) / window.frame.width
            let swap = differingPixels(idle, faceRect, live, faceRect, in: window)
            let stockDifference = differingPixels(idle, faceRect, idle, stock.frame, in: window)
            print("StepperFaceTests \(appearance.rawValue) scale \(scale) capture \(APSKAppKitStepperView.lastFaceCapture): picture vs its live control \(swap.differing)/\(swap.total) px differ (max channel \(swap.maxChannel)); picture vs stock NSStepper \(stockDifference.differing)/\(stockDifference.total) (max channel \(stockDifference.maxChannel))")
            XCTAssertEqual(swap.differing, 0, "\(appearance.rawValue) at \(scale)x: the picture and the live control differ in \(swap.differing) of \(swap.total) pixels (max channel \(swap.maxChannel))")
            XCTAssertEqual(stockDifference.differing, 0, "\(appearance.rawValue) at \(scale)x: the picture and a stock NSStepper differ in \(stockDifference.differing) of \(stockDifference.total) pixels")
            window.orderOut(nil)
        }
    }

    // MARK: - (b) Patches leave the live controls out of the window

    func testPatchingFortySteppersLaysOutNoLiveControl() throws {
        let (window, content) = makeWindow(size: NSSize(width: 260, height: 40 * 26 + 20))
        var views: [APSKAppKitStepperView] = []
        for index in 0..<40 {
            let view = makeStepper("Row \(index)", value: 0)
            place(view, at: NSPoint(x: 10, y: 10 + CGFloat(index) * 26), in: content)
            views.append(view)
        }
        content.layoutSubtreeIfNeeded()
        pumpMainRunloop(0.3)
        // One stepper a person touched; the other 39 stay idle.
        let touched = views[0]
        touched.keepsLiveStepper = true
        touched.engageLiveStepper()
        for tap in 1...30 {
            for (index, view) in views.enumerated() {
                view.show(Double((tap + index) % 100))
            }
            window.displayIfNeeded()
            pumpMainRunloop(0.02)
        }
        pumpMainRunloop(0.2)
        for (index, view) in views.enumerated().dropFirst() {
            XCTAssertNil(view.stepper.superview, "row \(index): the live control is out of the view tree")
            XCTAssertNil(view.stepper.window, "row \(index): the live control is out of the window")
            XCTAssertEqual(view.stepper.layoutPasses, 0, "row \(index): the live control was never laid out")
            XCTAssertNotNil(view.face.layer?.contents, "row \(index): the picture stands in")
            XCTAssertEqual(view.valueField.stringValue, String((30 + index) % 100), "row \(index) shows its patched value")
        }
        XCTAssertTrue(touched.stepper.window === window, "the touched stepper's control is live")
    }

    // MARK: - (c) The first click on an idle stepper steps

    func testTheFirstClickOnAnIdleStepperStepsOnceAndCallsTheAction() throws {
        let (window, content) = makeWindow(size: NSSize(width: 240, height: 80), onScreen: false)
        let view = makeStepper(value: 5)
        place(view, at: NSPoint(x: 20, y: 20), in: content)
        content.layoutSubtreeIfNeeded()
        let counter = ActionCounter(view)
        view.stepper.target = counter
        view.stepper.action = #selector(ActionCounter.stepped(_:))
        view.show(42)
        XCTAssertNil(view.stepper.superview)

        let bounds = view.face.bounds
        let upY = view.face.isFlipped ? bounds.minY + bounds.height * 0.25 : bounds.maxY - bounds.height * 0.25
        let point = view.face.convert(NSPoint(x: bounds.midX, y: upY), to: nil)
        let hit = content.hitTest(content.convert(point, from: nil))
        XCTAssertTrue(hit === view.face, "the click lands on the idle stepper's picture (got \(String(describing: hit)))")
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                               pressure: type == .leftMouseDown ? 1 : 0)!
        }
        NSApp.postEvent(mouse(.leftMouseUp), atStart: false)
        hit?.mouseDown(with: mouse(.leftMouseDown))
        XCTAssertEqual(counter.count, 1, "the first click calls the action once")
        XCTAssertEqual(view.stepper.doubleValue, 43, "the first click steps once, from the app's value")
        XCTAssertEqual(view.valueField.stringValue, "43")
        XCTAssertTrue(view.stepper.superview === view, "the live control took the click")

        // The next click lands on the live control itself (the pointer is
        // still over it).
        view.keepsLiveStepper = true
        let again = content.hitTest(content.convert(point, from: nil))
        XCTAssertTrue(again === view.stepper)
        NSApp.postEvent(mouse(.leftMouseUp), atStart: false)
        again?.mouseDown(with: mouse(.leftMouseDown))
        XCTAssertEqual(counter.count, 2)
        XCTAssertEqual(view.valueField.stringValue, "44")
    }

    // MARK: - (d) VoiceOver finds one incrementor per stepper

    private func incrementors(in element: AnyObject) -> [AnyObject] {
        var found: [AnyObject] = []
        for child in (element.accessibilityChildren?() ?? []) {
            let item = child as AnyObject
            if item.accessibilityRole?() == .incrementor {
                found.append(item)
            } else {
                found += incrementors(in: item)
            }
        }
        return found
    }

    private func label(_ element: AnyObject) -> String? {
        element.accessibilityLabel?() ?? nil
    }

    private func value(_ element: AnyObject) -> String? {
        let raw: Any? = element.accessibilityValue?() ?? nil
        if let text = raw as? String { return text }
        return (raw as? NSNumber).map { APSKAppKitStepperView.format($0.doubleValue, decimals: 0) }
    }

    private func increment(_ element: AnyObject) -> Bool { increment(element) }
    private func decrement(_ element: AnyObject) -> Bool { decrement(element) }

    func testVoiceOverFindsOneIncrementorPerStepperBeforeAndAfterEngagement() throws {
        let (_, content) = makeWindow(size: NSSize(width: 240, height: 120), onScreen: false)
        let views = (0..<3).map { makeStepper("Guests \($0)", value: Double($0 * 10)) }
        for (index, view) in views.enumerated() { place(view, at: NSPoint(x: 10, y: 10 + CGFloat(index) * 30), in: content) }
        content.layoutSubtreeIfNeeded()

        var found = incrementors(in: content)
        XCTAssertEqual(found.count, 3, "one incrementor per idle stepper")
        XCTAssertEqual(Set(found.compactMap(label)), ["Guests 0", "Guests 1", "Guests 2"])
        let second = try XCTUnwrap(found.first { label($0) == "Guests 1" })
        XCTAssertEqual(value(second), "10")
        views[1].show(40)
        XCTAssertEqual(value(second), "40", "VoiceOver reads the app's latest value")
        XCTAssertTrue(increment(second))
        XCTAssertEqual(views[1].valueField.stringValue, "41")
        XCTAssertEqual(value(second), "41")
        XCTAssertTrue(decrement(second))
        XCTAssertTrue(decrement(second))
        XCTAssertEqual(views[1].valueField.stringValue, "39")
        XCTAssertEqual(views[1].stepper.doubleValue, 39, "the control takes the value VoiceOver stepped to")

        // A person reaches for the first stepper: its live control joins.
        views[0].keepsLiveStepper = true
        views[0].engageLiveStepper()
        found = incrementors(in: content)
        XCTAssertEqual(found.count, 3, "still one incrementor per stepper")
        let first = try XCTUnwrap(found.first { label($0) == "Guests 0" })
        XCTAssertFalse(first === views[0].face, "the live control is the element now")
        XCTAssertEqual(value(first), "0")
        views[0].show(7)
        _ = increment(first)
        XCTAssertEqual(views[0].valueField.stringValue, "8")
        XCTAssertEqual(value(first), "8")
        _ = decrement(first)
        XCTAssertEqual(views[0].valueField.stringValue, "7")
    }

    // MARK: - (e) Tab reaches the stepper; the arrow keys step it

    private func key(_ special: NSEvent.SpecialKey, in window: NSWindow) -> NSEvent {
        let character = String(Character(UnicodeScalar(UInt32(special.rawValue))!))
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                context: nil, characters: character, charactersIgnoringModifiers: character,
                                isARepeat: false, keyCode: special == .upArrow ? 126 : 125)!
    }

    func testTabReachesTheStepperAndTheArrowKeysStepIt() throws {
        // Full keyboard access, as a person who tabs between controls sets it.
        UserDefaults.standard.setVolatileDomain(["AppleKeyboardUIMode": 2], forName: UserDefaults.argumentDomain)
        addTeardownBlock { UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain) }
        let (window, content) = makeWindow(size: NSSize(width: 240, height: 90), onScreen: false)
        let first = makeStepper("First", value: 5), second = makeStepper("Second", value: 20)
        // The key view loop runs top to bottom: the first stepper sits on top.
        place(first, at: NSPoint(x: 10, y: 50), in: content)
        place(second, at: NSPoint(x: 10, y: 10), in: content)
        content.layoutSubtreeIfNeeded()
        let stock = NSStepper()
        XCTAssertTrue(stock.acceptsFirstResponder, "full keyboard access is on (a stock NSStepper takes focus); NSApp says \(NSApp.isFullKeyboardAccessEnabled)")
        window.recalculateKeyViewLoop()
        window.makeFirstResponder(nil)
        first.show(42)

        window.selectNextKeyView(nil)
        pumpMainRunloop(0.1)
        let reached = window.firstResponder === first.stepper ? first : (window.firstResponder === second.stepper ? second : nil)
        XCTAssertNotNil(reached, "Tab reaches a stepper's live control (first responder: \(String(describing: window.firstResponder)))")
        XCTAssertTrue(window.firstResponder === first.stepper || window.firstResponder === second.stepper)
        window.sendEvent(key(.upArrow, in: window))
        if window.firstResponder === first.stepper {
            XCTAssertEqual(first.valueField.stringValue, "43", "the up arrow steps from the app's value")
        }
        window.sendEvent(key(.downArrow, in: window))
        window.sendEvent(key(.downArrow, in: window))
        if window.firstResponder === first.stepper {
            XCTAssertEqual(first.valueField.stringValue, "41")
        }
        // Tab moves on to the other stepper, and the first leaves the window.
        window.selectNextKeyView(nil)
        pumpMainRunloop(0.1)
        XCTAssertTrue(window.firstResponder === second.stepper, "the next Tab reaches the second stepper (first responder: \(String(describing: window.firstResponder)))")
        window.sendEvent(key(.upArrow, in: window))
        XCTAssertEqual(second.valueField.stringValue, "21")
        pumpMainRunloop(0.1)
        XCTAssertNil(first.stepper.superview, "the first stepper's control left the window once focus moved on")
    }
}

// MARK: - Window-server captures

private func windowServerCapture() -> ((NSWindow) -> CGImage?)? {
    typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
    let createImage = unsafeBitCast(symbol, to: CreateImage.self)
    let includingWindow: UInt32 = 1 << 3, boundsIgnoreFraming: UInt32 = 1 << 0, bestResolution: UInt32 = 1 << 3
    return { window in
        createImage(.null, includingWindow, UInt32(window.windowNumber), boundsIgnoreFraming | bestResolution)?.takeRetainedValue()
    }
}

private func saveCapture(_ image: CGImage, named name: String) {
    guard let dir = ProcessInfo.processInfo.environment["APSK_TEST_CAPTURE_DIR"] else { return }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    try? data?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
}

private func requireCompositedScreen(_ capture: (NSWindow) -> CGImage?) throws {
    let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 40, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    pumpMainRunloop(0.2)
    guard let image = capture(window) else { throw XCTSkip("the window server returned no image of a test window") }
    let rep = NSBitmapImageRep(cgImage: image)
    let color = (rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2) ?? .black).usingColorSpace(.sRGB) ?? .black
    if !(color.redComponent > 0.8 && color.greenComponent < 0.5 && color.blueComponent > 0.8) {
        throw XCTSkip("this screen does not composite window content, so on-screen pixels cannot be checked here")
    }
}

/// Pixels that differ between two same-size rectangles (window coordinates,
/// a borderless window) of two captures, compared byte for byte.
private func differingPixels(_ a: NSBitmapImageRep, _ rectA: NSRect, _ b: NSBitmapImageRep, _ rectB: NSRect,
                             in window: NSWindow) -> (differing: Int, total: Int, maxChannel: Int) {
    let scale = CGFloat(a.pixelsWide) / window.frame.width
    let columns = Int((rectA.width * scale).rounded()), rows = Int((rectA.height * scale).rounded())
    let ax = Int((rectA.minX * scale).rounded()), ay = Int(((window.frame.height - rectA.maxY) * scale).rounded())
    let bx = Int((rectB.minX * scale).rounded()), by = Int(((window.frame.height - rectB.maxY) * scale).rounded())
    var differing = 0, maxChannel = 0
    var pa = [Int](repeating: 0, count: 4), pb = [Int](repeating: 0, count: 4)
    for row in 0..<rows {
        for column in 0..<columns {
            a.getPixel(&pa, atX: ax + column, y: ay + row)
            b.getPixel(&pb, atX: bx + column, y: by + row)
            let channel = zip(pa, pb).map { abs($0 - $1) }.max() ?? 0
            if channel > 0 { differing += 1 }
            maxChannel = max(maxChannel, channel)
        }
    }
    return (differing, columns * rows, maxChannel)
}
#endif
