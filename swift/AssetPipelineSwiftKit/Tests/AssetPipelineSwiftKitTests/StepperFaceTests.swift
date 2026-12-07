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

private final class KeyboardAccessTestApplication: NSApplication {
    override var isFullKeyboardAccessEnabled: Bool { true }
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

    /// At 5 of 0...99, and at the minimum and the maximum (in case the
    /// control draws an arrow differently at a limit), in light and dark.
    func testAnIdleStepperLooksExactlyLikeTheLiveControl() throws {
        let capture = try XCTUnwrap(windowServerCapture(), "CGWindowListCreateImage is not available")
        try requireCompositedScreen(capture)
        let app = NSApplication.shared
        if !(app is FrontmostTestApplication), let original = object_getClass(app) {
            object_setClass(app, FrontmostTestApplication.self)
            addTeardownBlock { object_setClass(app, original) }
        }
        var floors: [NSAppearance.Name: PixelDifference] = [:]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for shown in [5.0, 0, 99] {
                let name = "\(appearance.rawValue)_\(Int(shown))"
                let (window, content) = makeWindow(size: NSSize(width: 240, height: 120), appearance: appearance)
                let view = makeStepper(value: shown)
                place(view, at: NSPoint(x: 20, y: 20), in: content)
                content.layoutSubtreeIfNeeded()
                pumpMainRunloop(0.5)
                XCTAssertNil(view.stepper.superview, "\(name): the idle stepper's control is out of the window")
                XCTAssertNotNil(view.face.layer?.contents, "\(name): the idle stepper shows its picture")
                let faceRect = view.face.convert(view.face.bounds, to: nil)
                // A stock NSStepper at the same value 50 points above, at the same pixel phase.
                let stock = NSStepper(frame: faceRect.offsetBy(dx: 0, dy: 50))
                stock.controlSize = view.stepper.controlSize
                stock.minValue = 0; stock.maxValue = 99; stock.doubleValue = 5
                content.addSubview(stock)
                pumpMainRunloop(0.3)
                // Set after the first draw and redrawn, so a stepper at a limit
                // shows the limit look.
                stock.doubleValue = shown
                stock.needsDisplay = true
                pumpMainRunloop(0.3)
                // The control: the same stock stepper drawn by Core Graphics
                // (cacheDisplay, the path the picture takes) and shown as a
                // layer's contents 60 points to its right.
                let stockRep = try XCTUnwrap(stock.bitmapImageRepForCachingDisplay(in: stock.bounds))
                stock.cacheDisplay(in: stock.bounds, to: stockRep)
                let control = NSView(frame: stock.frame.offsetBy(dx: 60, dy: 0))
                control.wantsLayer = true
                control.layer?.contentsScale = window.backingScaleFactor
                control.layer?.contents = stockRep.cgImage
                content.addSubview(control)
                pumpMainRunloop(0.3)
                let idleShot = try XCTUnwrap(capture(window))
                saveCapture(idleShot, named: "stepper_face_idle_\(name)")

                view.keepsLiveStepper = true
                view.engageLiveStepper()
                pumpMainRunloop(0.5)
                let liveShot = try XCTUnwrap(capture(window))
                saveCapture(liveShot, named: "stepper_face_live_\(name)")
                // A second control in the exact state of our live control (the
                // stock stepper at a limit does not take the limit look in a
                // test window): the live control itself drawn by Core Graphics,
                // shown 60 points to its right.
                let liveRep = try XCTUnwrap(view.stepper.bitmapImageRepForCachingDisplay(in: view.stepper.bounds))
                view.stepper.cacheDisplay(in: view.stepper.bounds, to: liveRep)
                let liveControl = NSView(frame: content.convert(view.stepper.bounds, from: view.stepper).offsetBy(dx: 60, dy: 0))
                liveControl.wantsLayer = true
                liveControl.layer?.contentsScale = window.backingScaleFactor
                liveControl.layer?.contents = liveRep.cgImage
                content.addSubview(liveControl)
                pumpMainRunloop(0.3)
                let liveControlShot = NSBitmapImageRep(cgImage: try XCTUnwrap(capture(window)))
                let liveFloor = differingPixels(liveControlShot, liveControl.convert(liveControl.bounds, to: nil),
                                                liveControlShot, faceRect, in: window)
                print("StepperFaceTests \(name): live floor (our live control drawn by Core Graphics vs by the window server) \(liveFloor)")

                let idle = NSBitmapImageRep(cgImage: idleShot), live = NSBitmapImageRep(cgImage: liveShot)
                let scale = CGFloat(idle.pixelsWide) / window.frame.width
                let swap = differingPixels(idle, faceRect, live, faceRect, in: window)
                let stockRect = stock.convert(stock.bounds, to: nil)
                let liveVsStock = differingPixels(live, faceRect, live, stockRect, in: window)
                saveDiff(idle, live, faceRect, in: window, named: "stepper_face_diff_\(name)")
                print("StepperFaceTests \(name) scale \(scale) capture \(APSKAppKitStepperView.lastFaceCapture): picture vs its live control \(swap); live control vs stock NSStepper \(liveVsStock)")
                let controlRect = control.convert(control.bounds, to: nil)
                let floor = differingPixels(idle, controlRect, idle, stockRect, in: window)
                print("StepperFaceTests \(name): platform floor (a stock stepper drawn by Core Graphics vs by the window server) \(floor)")
                // What a person sees: the picture is no further from the live
                // control than AppKit's own Core Graphics drawing of a stock
                // stepper is from the window server's drawing of the same
                // stepper. Both pictures go through the same CPU path, so the
                // two paths' round-off (fill a level or so apart, antialiased
                // chevron edges further) is the platform's noise floor, not a
                // number chosen to pass. Mid-range, where the stock stepper
                // has the same look as ours, the picture must also be the very
                // pixels of the control's picture, and the live control the
                // very pixels of the stock stepper.
                if shown == 5 {
                    floors[appearance] = floor
                    let pictureVsControl = differingPixels(idle, faceRect, idle, controlRect, in: window)
                    XCTAssertEqual(pictureVsControl.differing, 0, "\(name): the picture and the stock stepper's own picture differ: \(pictureVsControl)")
                    XCTAssertEqual(liveVsStock.differing, 0, "\(name): the live control and a stock NSStepper differ: \(liveVsStock)")
                }
                // The bound is the largest of three floors of the same two
                // drawing paths: the stock stepper at this value, the stock
                // stepper mid-range, and our live control in its exact state.
                var bound = floor
                bound.overTwo = max(bound.overTwo, liveFloor.overTwo)
                bound.maxChannel = max(bound.maxChannel, liveFloor.maxChannel)
                bound.sum = max(bound.sum, liveFloor.sum)
                if let mid = floors[appearance] {
                    bound.overTwo = max(bound.overTwo, mid.overTwo)
                    bound.maxChannel = max(bound.maxChannel, mid.maxChannel)
                    bound.sum = max(bound.sum, mid.sum)
                }
                XCTAssertLessThanOrEqual(swap.overTwo, bound.overTwo, "\(name) at \(scale)x: picture vs live \(swap); floor \(bound)")
                XCTAssertLessThanOrEqual(swap.maxChannel, bound.maxChannel, "\(name) at \(scale)x: picture vs live \(swap); floor \(bound)")
                XCTAssertLessThanOrEqual(swap.sum, bound.sum, "\(name) at \(scale)x: picture vs live \(swap); floor \(bound)")
                window.orderOut(nil)
            }
        }
    }

    /// A system color or accessibility display change throws the pictures
    /// away; every idle stepper on screen takes its picture again.
    func testALookChangeRetakesThePicturesOnScreen() throws {
        let (_, content) = makeWindow(size: NSSize(width: 240, height: 90), onScreen: false)
        let first = makeStepper("First"), second = makeStepper("Second")
        place(first, at: NSPoint(x: 10, y: 50), in: content)
        place(second, at: NSPoint(x: 10, y: 10), in: content)
        content.layoutSubtreeIfNeeded()
        let before = try XCTUnwrap(first.face.layer?.contents) as AnyObject
        XCTAssertTrue((second.face.layer?.contents as AnyObject?) === before, "steppers of one look share one picture")
        let generation = APSKAppKitStepperView.faceGeneration
        APSKAppKitStepperView.forgetFacePictures()
        XCTAssertEqual(APSKAppKitStepperView.faceGeneration, generation + 1)
        let after = try XCTUnwrap(first.face.layer?.contents) as AnyObject
        XCTAssertFalse(after === before, "the stepper on screen took a new picture")
        XCTAssertTrue((second.face.layer?.contents as AnyObject?) === after, "and every other idle stepper shows it")
    }

    // MARK: - (b) Patches leave the live controls out of the window

    func testPatchingFortySteppersLaysOutNoLiveControl() throws {
        // Two columns of 20, so the window fits any screen and sits away
        // from the pointer.
        let (window, content) = makeWindow(size: NSSize(width: 420, height: 20 * 26 + 20))
        var views: [APSKAppKitStepperView] = []
        for index in 0..<40 {
            let view = makeStepper("Row \(index)", value: 0)
            place(view, at: NSPoint(x: 10 + CGFloat(index / 20) * 200, y: 10 + CGFloat(index % 20) * 26), in: content)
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

    private func increment(_ element: AnyObject) -> Bool { element.accessibilityPerformIncrement?() ?? false }
    private func decrement(_ element: AnyObject) -> Bool { element.accessibilityPerformDecrement?() ?? false }

    /// Watches the accessibility notifications the steppers post.
    private func recordAccessibilityPosts() -> () -> [(AnyObject, NSAccessibility.Notification, [AnyObject])] {
        var posts: [(AnyObject, NSAccessibility.Notification, [AnyObject])] = []
        let original = APSKAppKitStepperView.postAccessibility
        APSKAppKitStepperView.postAccessibility = { element, notification, info in
            posts.append((element as AnyObject, notification, (info?[.uiElements] as? [AnyObject]) ?? []))
        }
        let running = APSKAppKitStepperView.voiceOverIsRunning
        APSKAppKitStepperView.voiceOverIsRunning = { false }
        addTeardownBlock {
            APSKAppKitStepperView.postAccessibility = original
            APSKAppKitStepperView.voiceOverIsRunning = running
        }
        return { posts }
    }

    func testVoiceOverFindsOneIncrementorPerStepperBeforeAndAfterEngagement() throws {
        let posts = recordAccessibilityPosts()
        let (_, content) = makeWindow(size: NSSize(width: 240, height: 120), onScreen: false)
        let views = (0..<3).map { makeStepper("Guests \($0)", value: Double($0 * 10)) }
        for (index, view) in views.enumerated() { place(view, at: NSPoint(x: 10, y: 10 + CGFloat(index) * 30), in: content) }
        content.layoutSubtreeIfNeeded()

        var found = incrementors(in: content)
        XCTAssertEqual(found.count, 3, "one incrementor per idle stepper")
        XCTAssertEqual(Set(found.compactMap(label)), ["Guests 0", "Guests 1", "Guests 2"])
        let second = try XCTUnwrap(found.first { label($0) == "Guests 1" })
        XCTAssertTrue(second === views[1].face)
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
        XCTAssertNil(views[1].stepper.superview, "VoiceOver's steps leave the live control out")
        // At a limit the step is refused, as NSStepper refuses it.
        views[1].show(99)
        XCTAssertFalse(increment(second))
        XCTAssertEqual(views[1].valueField.stringValue, "99")

        // A person reaches for the first stepper: its live control joins,
        // and VoiceOver is told which element took over.
        views[0].engageLiveStepper()
        let joined = try XCTUnwrap(posts().last)
        XCTAssertEqual(joined.1, .layoutChanged)
        XCTAssertTrue(joined.2.first === views[0].stepper, "the layout change names the live control")
        found = incrementors(in: content)
        XCTAssertEqual(found.count, 3, "still one incrementor per stepper")
        let others: [AnyObject] = [views[1].face, views[2].face]
        let first = try XCTUnwrap(found.first { item in !others.contains { $0 === item } }, "the live control is an incrementor")
        XCTAssertEqual(label(first), "Guests 0", "the live control (\(type(of: first))) carries the stepper's name")
        XCTAssertFalse(first === views[0].face, "the live control is the element now")
        XCTAssertEqual(value(first), "0")
        views[0].show(7)
        _ = increment(first)
        XCTAssertEqual(views[0].valueField.stringValue, "8")
        XCTAssertEqual(value(first), "8")
        _ = decrement(first)
        XCTAssertEqual(views[0].valueField.stringValue, "7")

        // The pointer has gone: the picture takes over again, and VoiceOver
        // is told so.
        views[0].releaseLiveStepperWhenIdle()
        pumpMainRunloop(0.05)
        XCTAssertNil(views[0].stepper.superview, "the live control left")
        let left = try XCTUnwrap(posts().last)
        XCTAssertEqual(left.1, .layoutChanged)
        XCTAssertTrue(left.2.first === views[0].face, "the layout change names the picture")
        found = incrementors(in: content)
        XCTAssertEqual(found.count, 3, "one incrementor per stepper after the swap back")
        let back = try XCTUnwrap(found.first { label($0) == "Guests 0" })
        XCTAssertTrue(back === views[0].face)
        XCTAssertEqual(value(back), "7")

        // While VoiceOver runs, a live control stays in.
        APSKAppKitStepperView.voiceOverIsRunning = { true }
        views[2].engageLiveStepper()
        views[2].releaseLiveStepperWhenIdle()
        pumpMainRunloop(0.05)
        XCTAssertTrue(views[2].stepper.superview === views[2], "VoiceOver may be on the live control: it stays")
        XCTAssertEqual(incrementors(in: content).count, 3)
    }

    func testVoiceOverStepsWrapLikeTheControl() {
        let overrides = StepperOverrides()
        overrides.wraps = NSNumber(value: true)
        let view = APSKAppKitStepperFactory.make(label: "Wraps", value: 9, minimum: 0, maximum: 9, overrides: overrides, actionToken: 0)
        XCTAssertTrue(view.face.accessibilityPerformIncrement())
        XCTAssertEqual(view.valueField.stringValue, "0")
        XCTAssertTrue(view.face.accessibilityPerformDecrement())
        XCTAssertEqual(view.valueField.stringValue, "9")
        let clamps = makeStepper(value: 0)
        XCTAssertFalse(clamps.face.accessibilityPerformDecrement(), "a non-wrapping stepper at its minimum stays")
        XCTAssertEqual(clamps.valueField.stringValue, "0")
    }

    // MARK: - (e) Tab reaches the stepper; the arrow keys step it

    private func key(_ special: NSEvent.SpecialKey, in window: NSWindow) -> NSEvent {
        let character = String(Character(UnicodeScalar(UInt32(special.rawValue))!))
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                context: nil, characters: character, charactersIgnoringModifiers: character,
                                isARepeat: false, keyCode: special == .upArrow ? 126 : 125)!
    }

    /// Tab as AppKit's key view loop runs it, from the first responder:
    /// the next (or previous) view in the loop that is in the window and
    /// shown becomes first responder. AppKit's own `selectNextKeyView` also
    /// asks `canBecomeKeyView`, which in a test process answers false even
    /// for a stock NSStepper that accepts focus (x3, m4-mini-01), so the
    /// harness walks the same loop itself.
    private func tab(_ window: NSWindow, forward: Bool = true) {
        var current = window.firstResponder as? NSView
        if let editor = current as? NSTextView, editor.isFieldEditor, let owner = editor.delegate as? NSView { current = owner }
        var target = forward ? current?.nextKeyView : current?.previousKeyView
        var steps = 0
        while let view = target, view.window !== window || view.isHiddenOrHasHiddenAncestor || !view.acceptsFirstResponder, steps < 20 {
            target = forward ? view.nextKeyView : view.previousKeyView
            steps += 1
        }
        if let target { window.makeFirstResponder(target) }
        pumpMainRunloop(0.1)
    }

    /// An arrow key, as the first responder receives it.
    private func press(_ special: NSEvent.SpecialKey, in window: NSWindow) {
        window.firstResponder?.keyDown(with: key(special, in: window))
    }

    func testTabReachesTheStepperAndTheArrowKeysStepIt() throws {
        // Full keyboard access, as a person who tabs between controls sets it.
        // A test process does not read a volatile AppleKeyboardUIMode, so
        // the app object itself answers that full keyboard access is on.
        let app = NSApplication.shared
        if !(app is KeyboardAccessTestApplication), let original = object_getClass(app) {
            object_setClass(app, KeyboardAccessTestApplication.self)
            addTeardownBlock { object_setClass(app, original) }
        }
        _ = recordAccessibilityPosts()

        // The control: stock AppKit controls in the same harness. If Tab
        // cannot reach these, the harness is at fault, not the stepper.
        let (stockWindow, stockContent) = makeWindow(size: NSSize(width: 240, height: 90))
        let stockField = NSTextField(frame: NSRect(x: 10, y: 50, width: 120, height: 22))
        let stockStepper = NSStepper(frame: NSRect(x: 10, y: 10, width: 19, height: 28))
        stockContent.addSubview(stockField)
        stockContent.addSubview(stockStepper)
        stockWindow.recalculateKeyViewLoop()
        XCTAssertTrue(stockWindow.makeFirstResponder(stockField))
        tab(stockWindow)
        XCTAssertTrue(stockWindow.firstResponder === stockStepper, "control: Tab reaches a stock NSStepper in this harness (first responder: \(String(describing: stockWindow.firstResponder)))")
        stockWindow.orderOut(nil)

        let (window, content) = makeWindow(size: NSSize(width: 240, height: 120))
        let field = NSTextField(frame: NSRect(x: 10, y: 88, width: 120, height: 22))
        content.addSubview(field)
        let first = makeStepper("First", value: 5), second = makeStepper("Second", value: 20)
        // The key view loop runs top to bottom: the field, then the first
        // stepper, then the second.
        place(first, at: NSPoint(x: 10, y: 50), in: content)
        place(second, at: NSPoint(x: 10, y: 10), in: content)
        content.layoutSubtreeIfNeeded()
        window.recalculateKeyViewLoop()
        XCTAssertTrue(window.makeFirstResponder(field))
        first.show(42)
        func focused() -> String { String(describing: window.firstResponder) }

        tab(window)
        XCTAssertTrue(window.firstResponder === first.stepper, "Tab reaches the first stepper's live control (first responder: \(focused()))")
        press(.upArrow, in: window)
        XCTAssertEqual(first.valueField.stringValue, "43", "the up arrow steps from the app's value")
        press(.downArrow, in: window)
        press(.downArrow, in: window)
        XCTAssertEqual(first.valueField.stringValue, "41")

        // Tab moves on to the second stepper, and the first leaves the window.
        tab(window)
        XCTAssertTrue(window.firstResponder === second.stepper, "the next Tab reaches the second stepper (first responder: \(focused()))")
        press(.upArrow, in: window)
        XCTAssertEqual(second.valueField.stringValue, "21")
        XCTAssertNil(first.stepper.superview, "the first stepper's control left the window once focus moved on")

        // Shift-Tab from a focused live stepper goes back to the first.
        tab(window, forward: false)
        XCTAssertTrue(window.firstResponder === first.stepper, "Shift-Tab reaches the first stepper (first responder: \(focused()))")
        XCTAssertNil(second.stepper.superview, "the second stepper's control left the window")

        // The pointer rests on the second stepper (live, not focused): Tab
        // still stops there, and Shift-Tab leaves it again.
        second.keepsLiveStepper = true
        second.engageLiveStepper()
        tab(window)
        XCTAssertTrue(window.firstResponder === second.stepper, "Tab reaches a hovered stepper (first responder: \(focused()))")
        tab(window, forward: false)
        XCTAssertTrue(window.firstResponder === first.stepper, "Shift-Tab leaves the hovered stepper (first responder: \(focused()))")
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

struct PixelDifference: CustomStringConvertible {
    var differing = 0, overTwo = 0, total = 0, maxChannel = 0, sum = 0
    var mean: Double { Double(sum) / Double(max(total, 1)) }
    var description: String {
        "\(differing)/\(total) px differ, \(overTwo) by more than 2 levels, max \(maxChannel), mean \(String(format: "%.2f", mean))"
    }
}

/// Pixels that differ between two same-size rectangles (window coordinates,
/// a borderless window) of two captures, compared channel by channel.
private func differingPixels(_ a: NSBitmapImageRep, _ rectA: NSRect, _ b: NSBitmapImageRep, _ rectB: NSRect,
                             in window: NSWindow) -> PixelDifference {
    let scale = CGFloat(a.pixelsWide) / window.frame.width
    let columns = Int((rectA.width * scale).rounded()), rows = Int((rectA.height * scale).rounded())
    let ax = Int((rectA.minX * scale).rounded()), ay = Int(((window.frame.height - rectA.maxY) * scale).rounded())
    let bx = Int((rectB.minX * scale).rounded()), by = Int(((window.frame.height - rectB.maxY) * scale).rounded())
    var result = PixelDifference()
    result.total = columns * rows
    var pa = [Int](repeating: 0, count: 4), pb = [Int](repeating: 0, count: 4)
    for row in 0..<rows {
        for column in 0..<columns {
            a.getPixel(&pa, atX: ax + column, y: ay + row)
            b.getPixel(&pb, atX: bx + column, y: by + row)
            let channel = zip(pa, pb).map { abs($0 - $1) }.max() ?? 0
            if channel > 0 { result.differing += 1 }
            if channel > 2 { result.overTwo += 1 }
            result.maxChannel = max(result.maxChannel, channel)
            result.sum += channel
        }
    }
    return result
}

/// Saves the difference over *rect*, ten times brighter and ten times larger.
private func saveDiff(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, _ rect: NSRect, in window: NSWindow, named name: String) {
    guard ProcessInfo.processInfo.environment["APSK_TEST_CAPTURE_DIR"] != nil else { return }
    let scale = CGFloat(a.pixelsWide) / window.frame.width
    let columns = Int((rect.width * scale).rounded()), rows = Int((rect.height * scale).rounded())
    let x0 = Int((rect.minX * scale).rounded()), y0 = Int(((window.frame.height - rect.maxY) * scale).rounded())
    guard columns > 0, rows > 0,
          let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: columns * 10, pixelsHigh: rows * 10,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
    var pa = [Int](repeating: 0, count: 4), pb = [Int](repeating: 0, count: 4)
    for row in 0..<rows {
        for column in 0..<columns {
            a.getPixel(&pa, atX: x0 + column, y: y0 + row)
            b.getPixel(&pb, atX: x0 + column, y: y0 + row)
            let level = min(255, (zip(pa, pb).map { abs($0 - $1) }.max() ?? 0) * 10)
            var pixel = [level, level, 0, 255]
            for dy in 0..<10 { for dx in 0..<10 { out.setPixel(&pixel, atX: column * 10 + dx, y: row * 10 + dy) } }
        }
    }
    if let image = out.cgImage { saveCapture(image, named: name) }
}
#endif
