// OverlayMotionCostTests — wave C6a, the native proofs that need a window on
// screen: the views after an accordion glide with it, the accordion and the
// toast add little main-thread time per display frame and play their motion
// tokens, a popover trigger's popover stays inside the screen's visible frame
// from every window edge and screen corner, and the state cursor's
// cursor-update path sets the cursor it names.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

/// Collects the main thread's busy spans: each run loop pass from waking to
/// going back to sleep, timed with the media clock.
private final class MainThreadBusyMeter {
    private(set) var spans: [(start: CFTimeInterval, end: CFTimeInterval)] = []
    private var wokeAt: CFTimeInterval?
    private var observer: CFRunLoopObserver?

    func start() {
        let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, 0) { [weak self] _, activity in
            guard let self else { return }
            let now = CACurrentMediaTime()
            if activity == .afterWaiting {
                self.wokeAt = now
            } else if let woke = self.wokeAt {
                self.spans.append((woke, now))
                self.wokeAt = nil
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = observer
    }

    func stop() {
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        observer = nil
    }

    /// The busy milliseconds in each 60 Hz display frame that overlaps one
    /// of `windows`, splitting a span that crosses a frame boundary.
    func frameCosts(in windows: [(start: CFTimeInterval, end: CFTimeInterval)], frame: CFTimeInterval = 1.0 / 60.0) -> [Double] {
        guard let origin = windows.map(\.start).min() else { return [] }
        var buckets: [Int: Double] = [:]
        var active = Set<Int>()
        for window in windows {
            let first = Int(((window.start - origin) / frame).rounded(.down))
            let last = Int(((window.end - origin) / frame).rounded(.down))
            for index in first...max(first, last) { active.insert(index) }
        }
        for span in spans {
            // Walk frame indices as integers, so a span that ends exactly on
            // a frame boundary cannot stall the walk on rounding.
            let first = Int(((span.start - origin) / frame).rounded(.down))
            let last = Int(((span.end - origin) / frame).rounded(.down))
            for index in first...max(first, last) where active.contains(index) {
                let frameStart = origin + Double(index) * frame
                let slice = min(span.end, frameStart + frame) - max(span.start, frameStart)
                if slice > 0 { buckets[index, default: 0] += slice * 1000 }
            }
        }
        return active.sorted().map { buckets[$0] ?? 0 }
    }
}

private func percentile(_ values: [Double], _ fraction: Double) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    let rank = Int((fraction * Double(sorted.count)).rounded(.up)) - 1
    return sorted[min(max(rank, 0), sorted.count - 1)]
}

/// Runs the main run loop for `seconds` so Core Animation commits and
/// dispatched work run as they would in the app.
private func spin(_ seconds: TimeInterval) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
}

private func onScreenWindow(frame: NSRect) throws -> NSWindow {
    let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
    content.wantsLayer = true
    window.contentView = content
    try OnScreenWindows.show(window)
    return window
}

/// One frame of a display-frame measurement: what one display frame lasts.
private let displayFrame: TimeInterval = 1.0 / 60.0

final class OverlayMotionCostTests: XCTestCase {
    private func accordion(reduceMotion: Bool = false) -> APSKAppKitAccordionView {
        let view = APSKAppKitAccordionView(titles: ["One", "Two", "Three"],
                                           contents: [NSTextField(labelWithString: "Alpha content"),
                                                      NSTextField(labelWithString: "Beta content"),
                                                      NSTextField(labelWithString: "Gamma content")],
                                           openIndex: nil, openChangeToken: 0, toggleToken: 0)
        view.reduceMotionOverride = reduceMotion
        // Spare height goes below the last view: the accordion keeps its own height.
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    /// An accordion with a label below it in a vertical stack view.
    private func stacked(reduceMotion: Bool = false) -> (NSStackView, APSKAppKitAccordionView, NSTextField) {
        let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 300, height: 400))
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.wantsLayer = true
        let view = accordion(reduceMotion: reduceMotion)
        let below = NSTextField(labelWithString: "Below the accordion")
        below.wantsLayer = true
        stack.addArrangedSubview(view)
        stack.addArrangedSubview(below)
        view.widthAnchor.constraint(equalToConstant: 300).isActive = true
        stack.layoutSubtreeIfNeeded()
        return (stack, view, below)
    }

    // MARK: Siblings glide

    func testViewsBelowTheAccordionGlideOnSpringSmooth() throws {
        let (_, view, below) = stacked()
        let before = below.frame.origin
        view.clickHeader(at: 0)
        XCTAssertNotEqual(below.frame.origin, before, "the label moved to its new place at once")
        let glide = try XCTUnwrap(below.layer?.animation(forKey: "apsk.accordion.sibling.position") as? CABasicAnimation)
        XCTAssertEqual(glide.keyPath, "position")
        XCTAssertTrue(glide.isAdditive)
        XCTAssertTrue(glide is CASpringAnimation)
        let from = try XCTUnwrap((glide.fromValue as? NSValue)?.pointValue)
        let moved = below.layer!.position
        XCTAssertNotEqual(from.y, 0, accuracy: 0.01, "the glide starts from the old place")
        XCTAssertEqual((glide.toValue as? NSValue)?.pointValue, .zero)
        XCTAssertEqual(glide.duration, AssetPipelineMotion.springSmooth.settleDuration, accuracy: displayFrame)
        print("[C6a siblings] label moved \(String(format: "%.1f", from.y)) pt (layer y now \(moved.y)); glide duration \(String(format: "%.3f", glide.duration)) s, spring-smooth settles in \(AssetPipelineMotion.springSmooth.settleDuration) s")
        // Closing glides back the same way.
        view.clickHeader(at: 0)
        XCTAssertNotNil(below.layer?.animation(forKey: "apsk.accordion.sibling.position"))
    }

    func testViewsBelowTheAccordionJumpUnderReduceMotion() {
        let (_, view, below) = stacked(reduceMotion: true)
        let before = below.frame.origin
        view.clickHeader(at: 1)
        below.superview?.layoutSubtreeIfNeeded()
        XCTAssertNotEqual(below.frame.origin, before)
        XCTAssertNil(below.layer?.animation(forKey: "apsk.accordion.sibling.position"), "no slide under Reduce Motion")
    }

    func testFollowingSiblingsAreOnlyTheViewsAfterTheAccordion() {
        let (stack, view, below) = stacked()
        let above = NSTextField(labelWithString: "Above")
        stack.insertArrangedSubview(above, at: 0)
        XCTAssertEqual(view.followingSiblings(), [below])
    }

    /// An accordion inside a card-like stack inside a column: the label after
    /// the card in the column glides too, and the walk stops at the window's
    /// content view.
    func testViewsAfterAnAncestorOfTheAccordionGlide() throws {
        let window = try onScreenWindow(frame: NSRect(x: 120, y: 120, width: 360, height: 480))
        defer { window.orderOut(nil) }
        let content = try XCTUnwrap(window.contentView)
        let column = NSStackView(frame: NSRect(x: 0, y: 0, width: 320, height: 460))
        column.orientation = .vertical
        column.alignment = .leading
        column.wantsLayer = true
        let card = NSStackView()
        card.orientation = .vertical
        card.alignment = .leading
        card.wantsLayer = true
        card.setHuggingPriority(.required, for: .vertical)
        let view = accordion()
        card.addArrangedSubview(view)
        view.widthAnchor.constraint(equalToConstant: 300).isActive = true
        let afterCard = NSTextField(labelWithString: "After the card")
        afterCard.wantsLayer = true
        column.addArrangedSubview(card)
        column.addArrangedSubview(afterCard)
        content.addSubview(column)
        content.layoutSubtreeIfNeeded()

        let walk = view.followingViews()
        XCTAssertEqual(walk.views, [afterCard], "the accordion is the card's last view, so only the view after the card moves")
        XCTAssertTrue(walk.top === content, "the walk ends at the window's content view")

        let before = afterCard.frame.origin
        view.clickHeader(at: 0)
        XCTAssertNotEqual(afterCard.frame.origin, before, "the label after the card moved to its new place at once")
        let glide = try XCTUnwrap(afterCard.layer?.animation(forKey: "apsk.accordion.sibling.position") as? CABasicAnimation)
        XCTAssertTrue(glide.isAdditive)
        XCTAssertTrue(glide is CASpringAnimation)
        XCTAssertEqual(glide.duration, AssetPipelineMotion.springSmooth.settleDuration, accuracy: displayFrame)
    }

    /// The walk both platforms use, on plain objects: the views after the
    /// path at each level, hidden views skipped, stopping below a scroll
    /// container and at the root.
    func testFollowingViewsWalkCoversEveryLevelAndStops() {
        final class Node {
            let name: String
            weak var parent: Node?
            var children: [Node] = []
            var isHidden = false
            var isScroll = false
            var isRoot = false
            init(_ name: String, _ children: [Node] = []) {
                self.name = name
                self.children = children
                children.forEach { $0.parent = self }
            }
        }
        func walk(_ start: Node) -> APSKFollowingViews.Walk<Node> {
            APSKFollowingViews.walk(from: start, parent: { $0.parent }, orderedChildren: { $0.children },
                                    isHidden: { $0.isHidden }, isScrollContainer: { $0.isScroll }, isRoot: { $0.isRoot })
        }
        let accordion = Node("accordion")
        let inCard = Node("in card")
        let hidden = Node("hidden")
        hidden.isHidden = true
        let card = Node("card", [Node("card title"), accordion, inCard, hidden])
        let afterCard = Node("after card")
        let column = Node("column", [Node("header"), card, afterCard])
        let root = Node("root", [column, Node("footer")])
        root.isRoot = true
        let window = Node("window", [root, Node("outside the root")])
        _ = window

        let full = walk(accordion)
        XCTAssertEqual(full.views.map(\.name), ["in card", "after card", "footer"])
        XCTAssertTrue(full.top === root)

        root.isRoot = false
        column.isScroll = true
        let inScroll = walk(accordion)
        XCTAssertEqual(inScroll.views.map(\.name), ["in card"], "nothing after a scroll view's document moves")
        XCTAssertTrue(inScroll.top === card)

        let loose = Node("loose")
        XCTAssertTrue(walk(loose).views.isEmpty)
        XCTAssertNil(walk(loose).top)
    }

    // MARK: Per-frame cost and motion tokens

    func testAccordionAndToastAddLittleMainThreadTimePerFrame() throws {
        let window = try onScreenWindow(frame: NSRect(x: 160, y: 160, width: 360, height: 420))
        defer { window.orderOut(nil) }
        let content = try XCTUnwrap(window.contentView)
        let stack = NSStackView(frame: NSRect(x: 20, y: 80, width: 320, height: 320))
        stack.orientation = .vertical
        stack.alignment = .leading
        let view = accordion()
        let below = NSTextField(labelWithString: "Below the accordion")
        stack.addArrangedSubview(view)
        stack.addArrangedSubview(below)
        view.widthAnchor.constraint(equalToConstant: 320).isActive = true
        content.addSubview(stack)
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: true,
                                        closeToken: 0, actionToken: 0, dismissToken: 0)
        toast.reduceMotionOverride = false
        toast.frame = NSRect(x: 20, y: 16, width: 320, height: 48)
        content.addSubview(toast)
        content.layoutSubtreeIfNeeded()
        // One warm-up pass loads fonts, icon paths and the spring solver.
        view.clickHeader(at: 0); spin(0.8); view.clickHeader(at: 0); spin(0.8)
        toast.present(); spin(0.5)
        // The first XCTest wait sets up its waiter (20 to 30 ms on the main
        // thread); it runs here, so the measured window holds only the views.
        let warmLeft = expectation(description: "warm-up toast left")
        toast.onExit = { _ in warmLeft.fulfill() }
        toast.leave(.close)
        wait(for: [warmLeft], timeout: 2)
        spin(0.3)

        let smooth = AssetPipelineMotion.springSmooth.settleDuration
        let snappy = AssetPipelineMotion.springSnappy.settleDuration
        let fast = AssetPipelineMotion.durationFast
        var durationErrors: [String] = []
        var durationChecks = 0
        func check(_ name: String, _ animation: CAAnimation?, _ token: TimeInterval) {
            durationChecks += 1
            guard let animation else { durationErrors.append("\(name): missing"); return }
            if abs(animation.duration - token) > displayFrame {
                durationErrors.append("\(name): \(animation.duration) s vs token \(token) s")
            }
        }

        let meter = MainThreadBusyMeter()
        meter.start()
        var windows: [(start: CFTimeInterval, end: CFTimeInterval)] = []
        for click in 0..<30 {
            // Open then close each header in turn, so every click moves the label.
            let header = (click / 2) % 3
            let start = CACurrentMediaTime()
            view.clickHeader(at: header)
            let index = header
            check("accordion height", view.clips[index].layer?.animation(forKey: "apsk.accordion.height"), smooth)
            check("accordion chevron", view.headers[header].chevron.animation(forKey: "apsk.chevron"), smooth)
            check("accordion sibling", below.layer?.animation(forKey: "apsk.accordion.sibling.position"), smooth)
            durationChecks += 1
            if abs((view.lastMotion?.duration ?? 0) - smooth) > displayFrame { durationErrors.append("accordion lastMotion: \(view.lastMotion?.duration ?? 0) s") }
            spin(smooth + 0.03)
            windows.append((start, start + smooth))
        }
        var exitWall: [Double] = []
        for _ in 0..<30 {
            let enter = CACurrentMediaTime()
            toast.present()
            check("toast rise", toast.layer?.animation(forKey: "apsk.toast.rise"), snappy)
            check("toast enter opacity", toast.layer?.animation(forKey: "apsk.toast.opacity"), snappy)
            spin(snappy + 0.03)
            windows.append((enter, enter + snappy))
            let leave = CACurrentMediaTime()
            let left = expectation(description: "toast left")
            toast.onExit = { _ in exitWall.append((CACurrentMediaTime() - leave) * 1000); left.fulfill() }
            toast.leave(.close)
            check("toast exit opacity", toast.layer?.animation(forKey: "apsk.toast.opacity"), fast)
            wait(for: [left], timeout: 2)
            spin(0.03)
            windows.append((leave, leave + fast))
        }
        meter.stop()

        let costs = meter.frameCosts(in: windows)
        let working = costs.filter { $0 > 0 }
        let p95 = percentile(costs, 0.95)
        let maxCost = costs.max() ?? 0
        print(String(format: "[C6a per-frame] frames=%d (with main-thread work: %d) busy p50=%.3f ms p95=%.3f ms max=%.3f ms; working-frames p95=%.3f ms; accordion clicks=30 toast cycles=30",
                     costs.count, working.count, percentile(costs, 0.5), p95, maxCost, percentile(working, 0.95)))
        print(String(format: "[C6a per-frame] toast exit wall time (leave to completion) p50=%.1f ms max=%.1f ms vs duration-fast %.0f ms",
                     percentile(exitWall, 0.5), exitWall.max() ?? 0, fast * 1000))
        print("[C6a tokens] spring-smooth \(smooth) s, spring-snappy \(snappy) s, duration-fast \(fast) s; \(durationChecks) animation durations checked within \(String(format: "%.1f", displayFrame * 1000)) ms; mismatches: \(durationErrors.count)")
        XCTAssertGreaterThan(costs.count, 1000, "the measurement covered the animations' frames")
        XCTAssertLessThanOrEqual(p95, 4, "p95 main-thread time per frame")
        XCTAssertLessThanOrEqual(maxCost, 16, "no frame over 16 ms")
        XCTAssertEqual(durationErrors, [])
    }

    // MARK: Popover stays on screen

    func testPopoverStaysInsideTheVisibleFrameFromEveryEdgeAndCorner() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let visible = screen.visibleFrame
        let size = NSSize(width: 360, height: 240)
        let corners = [
            ("bottom-left", NSPoint(x: visible.minX, y: visible.minY)),
            ("bottom-right", NSPoint(x: visible.maxX - size.width, y: visible.minY)),
            ("top-left", NSPoint(x: visible.minX, y: visible.maxY - size.height - 28)),
            ("top-right", NSPoint(x: visible.maxX - size.width, y: visible.maxY - size.height - 28)),
        ]
        var shown = 0
        var failures: [String] = []
        var worstMargin = CGFloat.greatestFiniteMagnitude
        for (corner, origin) in corners {
            let window = try onScreenWindow(frame: NSRect(origin: origin, size: size))
            defer { window.orderOut(nil) }
            let content = try XCTUnwrap(window.contentView)
            for (edgeName, place) in [("top", 0), ("bottom", 1), ("leading", 2), ("trailing", 3)] {
                for arrow in Int32(0)...3 {
                    let content2 = NSTextField(labelWithString: "Popover content that is fairly wide")
                    let trigger = APSKAppKitPopoverTrigger(label: "Open", content: content2, preferredEdge: apskPopoverEdge(arrow),
                                                           size: NSSize(width: 300, height: 180), dismissToken: 0)
                    trigger.popover.animates = false
                    trigger.translatesAutoresizingMaskIntoConstraints = true
                    let bounds = content.bounds
                    let triggerSize = NSSize(width: 70, height: 28)
                    let frame: NSRect
                    switch place {
                    case 0: frame = NSRect(x: bounds.midX - 35, y: bounds.maxY - triggerSize.height - 2, width: 70, height: 28)
                    case 1: frame = NSRect(x: bounds.midX - 35, y: 2, width: 70, height: 28)
                    case 2: frame = NSRect(x: 2, y: bounds.midY - 14, width: 70, height: 28)
                    default: frame = NSRect(x: bounds.maxX - 72, y: bounds.midY - 14, width: 70, height: 28)
                    }
                    trigger.frame = frame
                    content.addSubview(trigger)
                    let pointer = Unmanaged.passUnretained(trigger as NSView).toOpaque()
                    apskPopoverTriggerShow(pointer)
                    spin(0.05)
                    var out = [Double](repeating: 0, count: 8)
                    let isShown = apskPopoverTriggerFrames(pointer, &out)
                    let label = "\(corner) window, trigger at \(edgeName) edge, arrow \(arrow)"
                    if isShown == 1 {
                        shown += 1
                        let popover = NSRect(x: out[0], y: out[1], width: out[2], height: out[3])
                        let screenFrame = NSRect(x: out[4], y: out[5], width: out[6], height: out[7])
                        let margin = min(popover.minX - screenFrame.minX, popover.minY - screenFrame.minY,
                                         screenFrame.maxX - popover.maxX, screenFrame.maxY - popover.maxY)
                        worstMargin = min(worstMargin, margin)
                        if !screenFrame.contains(popover) { failures.append("\(label): \(popover) outside \(screenFrame)") }
                    } else {
                        failures.append("\(label): popover did not show")
                    }
                    apskPopoverTriggerClose(pointer)
                    spin(0.02)
                    trigger.removeFromSuperview()
                }
            }
        }
        print("[C6a popover] screen visible frame \(visible); \(shown) of 64 popovers shown; every one inside: \(failures.isEmpty); smallest margin to the visible frame \(String(format: "%.1f", worstMargin)) pt")
        XCTAssertEqual(shown, 64)
        XCTAssertEqual(failures, [])
    }

    func testPopoverArrowEdgeFacesTheTrigger() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let window = try onScreenWindow(frame: NSRect(x: screen.visibleFrame.midX - 200, y: screen.visibleFrame.midY - 200,
                                                  width: 400, height: 400))
        defer { window.orderOut(nil) }
        var sides: [String] = []
        for arrow in Int32(0)...3 {
            let trigger = APSKAppKitPopoverTrigger(label: "Open", content: NSTextField(labelWithString: "Body"),
                                                   preferredEdge: apskPopoverEdge(arrow), size: NSSize(width: 120, height: 60),
                                                   dismissToken: 0)
            trigger.popover.animates = false
            trigger.translatesAutoresizingMaskIntoConstraints = true
            trigger.frame = NSRect(x: 165, y: 186, width: 70, height: 28)
            window.contentView?.addSubview(trigger)
            trigger.show()
            spin(0.05)
            let anchor = window.convertToScreen(trigger.convert(trigger.bounds, to: nil))
            let popover = trigger.popoverScreenFrame
            let side: String
            if popover.minY >= anchor.maxY - 1 { side = "top" }
            else if popover.maxY <= anchor.minY + 1 { side = "bottom" }
            else if popover.maxX <= anchor.minX + 1 { side = "leading" }
            else if popover.minX >= anchor.maxX - 1 { side = "trailing" }
            else { side = "overlapping" }
            sides.append(side)
            trigger.popover.close()
            spin(0.02)
            trigger.removeFromSuperview()
        }
        print("[C6a popover edge] arrows on the top, bottom, leading, trailing side opened the popover on the trigger's: \(sides)")
        XCTAssertEqual(sides, ["bottom", "top", "trailing", "leading"], "the arrow sits on the side facing the trigger")
    }

    // MARK: Menu button menu stays on screen

    /// The pop-up button AppKit draws inside the SwiftUI menu facade.
    private func popUpButton(in view: NSView) -> NSPopUpButton? {
        if let button = view as? NSPopUpButton { return button }
        for subview in view.subviews { if let found = popUpButton(in: subview) { return found } }
        return nil
    }

    /// The screen frames (AppKit coordinates) of this process’s open menu
    /// windows, read from the window server while the menu tracks.
    private func openMenuFrames() -> [NSRect] {
        let pid = ProcessInfo.processInfo.processIdentifier
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? Int32) == pid,
                  (info[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.popUpMenuWindow)),
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = bounds["X"], let y = bounds["Y"], let width = bounds["Width"], let height = bounds["Height"]
            else { return nil }
            return NSRect(x: x, y: primaryHeight - y - height, width: width, height: height)
        }
    }

    func testMenuButtonMenuStaysInsideTheVisibleFrame() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let visible = screen.visibleFrame
        let size = NSSize(width: 300, height: 200)
        let origins = [NSPoint(x: visible.minX, y: visible.minY), NSPoint(x: visible.maxX - size.width, y: visible.minY),
                       NSPoint(x: visible.minX, y: visible.maxY - size.height - 28),
                       NSPoint(x: visible.maxX - size.width, y: visible.maxY - size.height - 28)]
        var measured = 0
        var sample = NSRect.zero
        var failures: [String] = []
        for origin in origins {
            let window = try onScreenWindow(frame: NSRect(origin: origin, size: size))
            defer { window.orderOut(nil) }
            let overrides = MenuButtonOverrides()
            overrides.itemLabels = (1...12).map { "Invoice action number \($0)" }
            overrides.itemTokens = Array(repeating: 0, count: 12)
            let host = MenuButtonFacade.makeMenuButton(label: "Actions", overrides: overrides)
            for place in 0..<4 {
                host.removeFromSuperview()
                let frame: NSRect
                switch place {
                case 0: frame = NSRect(x: 110, y: size.height - 30, width: 90, height: 26)
                case 1: frame = NSRect(x: 110, y: 2, width: 90, height: 26)
                case 2: frame = NSRect(x: 2, y: 87, width: 90, height: 26)
                default: frame = NSRect(x: size.width - 92, y: 87, width: 90, height: 26)
                }
                host.frame = frame
                window.contentView?.addSubview(host)
                window.contentView?.layoutSubtreeIfNeeded()
                spin(0.05)
                guard let button = popUpButton(in: host), let menu = button.menu else {
                    failures.append("no pop-up button inside the menu facade")
                    break
                }
                var frames: [NSRect] = []
                RunLoop.main.perform(inModes: [.eventTracking]) {
                    // Give the menu window a moment to order in, then read it.
                    let deadline = Date(timeIntervalSinceNow: 0.3)
                    while frames.isEmpty && Date() < deadline {
                        RunLoop.current.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.02))
                        frames = self.openMenuFrames()
                    }
                    menu.cancelTracking()
                }
                DispatchQueue.main.async { button.performClick(nil) }
                spin(0.6)
                if frames.isEmpty { failures.append("\(origin) place \(place): no menu window seen"); continue }
                for menuFrame in frames {
                    measured += 1
                    sample = menuFrame
                    if !visible.contains(menuFrame) { failures.append("\(origin) place \(place): \(menuFrame) outside \(visible)") }
                }
            }
        }
        print("[C6a menu] \(measured) menu windows measured from 16 placements (last menu frame \(sample)); every one inside the visible frame: \(failures.isEmpty); \(failures.prefix(3))")
        XCTAssertEqual(failures, [])
        XCTAssertGreaterThanOrEqual(measured, 16)
    }

    // MARK: State cursor

    func testStateCursorUpdateSetsPointingHandThenNotAllowed() throws {
        let window = try onScreenWindow(frame: NSRect(x: 200, y: 200, width: 120, height: 60))
        defer { window.orderOut(nil) }
        let host = NSButton(title: "Save", target: nil, action: nil)
        host.frame = NSRect(x: 10, y: 10, width: 80, height: 30)
        host.wantsLayer = true
        window.contentView?.addSubview(host)
        let effect = APSKStateCursorEffect(name: .pointingHand)
        effect.attach(to: try XCTUnwrap(host.layer))
        let area = try XCTUnwrap(host.trackingAreas.first { $0.options.contains(.cursorUpdate) })
        let owner = try XCTUnwrap(area.owner as? NSResponder)
        let event = try XCTUnwrap(NSEvent.enterExitEvent(with: .cursorUpdate, location: NSPoint(x: 20, y: 20), modifierFlags: [],
                                                         timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                         eventNumber: 0, trackingNumber: 0, userData: nil))
        NSCursor.arrow.set()
        owner.cursorUpdate(with: event)
        XCTAssertEqual(NSCursor.current, .pointingHand, "pointing hand at rest")
        effect.apply(state: .disabled)
        owner.cursorUpdate(with: event)
        XCTAssertEqual(NSCursor.current, .operationNotAllowed, "not allowed while disabled")
        effect.apply(state: .rest)
        owner.cursorUpdate(with: event)
        XCTAssertEqual(NSCursor.current, .pointingHand)
        print("[C6a cursor] cursor-update path set pointingHand at rest and operationNotAllowed when disabled")
        effect.detach()
        NSCursor.arrow.set()
    }
}
#endif
