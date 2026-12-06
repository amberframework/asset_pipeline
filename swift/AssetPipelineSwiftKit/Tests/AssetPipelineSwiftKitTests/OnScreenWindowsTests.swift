// OnScreenWindowsTests — a run without AP_WINDOW_TESTS=1 puts no window on
// screen: the gate skips, every test source orders windows front only
// through OnScreenWindows, and every function that shows a popover, menu,
// sheet or picker gets its window through the gate first.

#if os(macOS)
import AppKit
import XCTest

final class OnScreenWindowsTests: XCTestCase {
    func testWindowsMayOpenOnlyWhenTheRunSetsTheVariableToOne() {
        XCTAssertTrue(OnScreenWindows.mayOpen(in: ["AP_WINDOW_TESTS": "1"]))
        XCTAssertFalse(OnScreenWindows.mayOpen(in: [:]))
        XCTAssertFalse(OnScreenWindows.mayOpen(in: ["AP_WINDOW_TESTS": ""]))
        XCTAssertFalse(OnScreenWindows.mayOpen(in: ["AP_WINDOW_TESTS": "0"]))
        XCTAssertFalse(OnScreenWindows.mayOpen(in: ["AP_WINDOW_TESTS": "true"]))
    }

    func testABareRunSkipsAndLeavesTheWindowOffScreen() {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 20, height: 20),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        XCTAssertThrowsError(try OnScreenWindows.show(window, in: [:])) { error in
            XCTAssertTrue(error is XCTSkip, "the gate threw \(error), not XCTSkip")
        }
        XCTAssertFalse(window.isVisible, "the gate put a window on screen in a bare run")
        XCTAssertThrowsError(try OnScreenWindows.requireAllowed(in: ["AP_WINDOW_TESTS": "0"])) { error in
            XCTAssertTrue(error is XCTSkip)
        }
        XCTAssertNoThrow(try OnScreenWindows.requireAllowed(in: ["AP_WINDOW_TESTS": "1"]))
    }

    /// Every call that orders a window onto the screen lives in
    /// OnScreenWindows.swift, and every function that shows a popover, menu,
    /// sheet or picker gets its window through the gate (or a helper that
    /// calls it) in the same function, so a new on-screen test cannot skip
    /// the gate by accident.
    func testOnlyTheGateOrdersWindowsOntoTheScreen() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
        var offenders: [String] = []
        var scanned = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let name = url.lastPathComponent
            guard name != "OnScreenWindows.swift", name != "OnScreenWindowsTests.swift" else { continue }
            scanned += 1
            offenders += Self.offenders(in: try String(contentsOf: url, encoding: .utf8), named: name)
        }
        XCTAssertGreaterThan(scanned, 10, "the scan found too few test sources in \(directory.path)")
        XCTAssertEqual(offenders, [], offenders.joined(separator: "\n"))
    }

/// The scan judges each function on its own: an ungated popover in a
/// file whose other tests use the gate, a gate that comes after the
/// popover, the conditional calls, and a window ordered front outside
/// the gate; a commented-out call does not count.
func testTheScanChecksEachFunctionOnItsOwn() {
    let source = """
    // APSKAppKitPopoverTrigger and NSPopUpButton are used below.
    let usesTrigger = APSKAppKitPopoverTrigger.self
    let usesPopUp = NSPopUpButton.self
    func testGated() throws { let window = try onScreenWindow(frame: .zero); trigger.show(relativeTo: .zero) }
    func testUngated() { trigger.show(relativeTo: .zero) }
    func testGateTooLate() throws { trigger.show(); _ = try onScreenWindow(frame: .zero) }
    func testPopUpClick() { button.performClick(nil) }
    func testRealMenu() { button.openMenu() }
    func testQuietMenu() { let button = split(); button.openMenu() }
    init() { trigger.toggle() }
    private func helper() { window.orderFrontRegardless() }
    // window.orderFront(nil)
    """
    let found = Self.offenders(in: source, named: "Sample.swift")
    let joined = found.joined(separator: "\n")
    XCTAssertEqual(found.count, 6, joined)
    for flagged in ["testUngated", "testGateTooLate", "testPopUpClick", "testRealMenu", "init()", "orderFront"] {
        XCTAssertTrue(found.contains { $0.contains(flagged) }, "\(flagged) was not flagged:\n\(joined)")
    }
    for passed in ["testGated()", "testQuietMenu"] {
        XCTAssertFalse(found.contains { $0.contains(passed) }, "\(passed) was flagged:\n\(joined)")
    }
}

    // MARK: - The scan

    private static let ordersFront = ["orderFront", "makeKeyAndOrderFront", "orderBack", "orderWindow(", "makeKeyWindow()"]

    /// Calls a function must make before it shows anything: the gate, or a
    /// helper that calls the gate before its window appears.
    private static let gatedWindow = ["OnScreenWindows.show(", "OnScreenWindows.requireAllowed(", "onScreenWindow(",
                                      "hostInFrontmostWindow(", "requireCompositedScreen("]

    /// Calls that replace a split button's menu with a stand-in, so its
    /// `openMenu()` shows nothing: assigning `presentMenu`, or the
    /// SegmentedAndSplitTests helper that does.
    private static let quietMenu = ["presentMenu =", "split()"]

    private static let declaration = try! NSRegularExpression(
        pattern: #"^\s*(@\w+(\([^)]*\))?\s+)*((private|fileprivate|internal|public|open|override|static|class|final|nonisolated|mutating|required|convenience)\s+)*(func\s|init\s*[(<?]|deinit\b)"#)

    /// What breaks the rules in one test source called *name*.
    private static func offenders(in text: String, named name: String) -> [String] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        let code = lines.joined(separator: "\n")
        var found = ordersFront.filter { code.contains($0) }.map { "\(name) calls \($0); use OnScreenWindows.show" }
        let shows = showingCalls(in: code)
        for function in functions(in: lines) {
            let body = function.joined(separator: "\n")
            var calls = shows.filter { body.contains($0) }
            if body.contains("openMenu()"), !quietMenu.contains(where: body.contains) { calls.append("openMenu()") }
            guard let firstShow = calls.compactMap({ body.range(of: $0)?.lowerBound }).min() else { continue }
            let firstGate = gatedWindow.compactMap { body.range(of: $0)?.lowerBound }.min()
            if let firstGate, firstGate < firstShow { continue }
            let head = function.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "?"
            found.append("\(name): \(head) shows \(calls) without a gated window first")
        }
        return found
    }

    /// Calls that put a popover, menu, sheet, picker or window on screen. A
    /// popover trigger's `show()` / `toggle()` and a pop-up button's click
    /// count where the source uses those controls
    /// (a split button's `openMenu()` counts per function, unless that
    /// function replaces `presentMenu`; see `quietMenu`).
    private static func showingCalls(in code: String) -> [String] {
        var calls = [".show(relativeTo", "apskPopoverTriggerShow", "popUp(positioning", "runModal", "beginSheet",
                     "showPicker(", "popUpContextMenu", "setIsVisible(true", "showWindow(", "NSApp.activate",
                     "activate(ignoringOtherApps"]
        if code.contains("APSKAppKitPopoverTrigger") { calls += [".show()", ".toggle()"] }
        if code.contains("NSPopUpButton") { calls.append("performClick") }
        return calls
    }

    /// *lines* cut at each `func`, `init` or `deinit` declaration, so each
    /// piece is one function.
    private static func functions(in lines: [Substring]) -> [[Substring]] {
        var pieces: [[Substring]] = [[]]
        for line in lines {
            let text = String(line)
            if declaration.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil { pieces.append([]) }
            pieces[pieces.count - 1].append(line)
        }
        return pieces.filter { !$0.isEmpty }
    }
}
#endif
