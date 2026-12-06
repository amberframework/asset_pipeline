// OnScreenWindowsTests — a run without AP_WINDOW_TESTS=1 puts no window on
// screen: the gate skips, and every test source reaches the screen only
// through OnScreenWindows.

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
    /// OnScreenWindows.swift, and a source that shows a popover or menu calls
    /// the gate, so a new on-screen test cannot skip it by accident.
    func testOnlyTheGateOrdersWindowsOntoTheScreen() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let ordersFront = ["orderFront", "makeKeyAndOrderFront", "orderBack", "orderWindow(", "makeKeyWindow()"]
        let showsOther = [".show(relativeTo", "apskPopoverTriggerShow", "popUp(positioning", "runModal", "beginSheet"]
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
        var offenders: [String] = []
        var scanned = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let name = url.lastPathComponent
            guard name != "OnScreenWindows.swift", name != "OnScreenWindowsTests.swift" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            scanned += 1
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            for call in ordersFront where code.contains(call) {
                offenders.append("\(name) calls \(call); use OnScreenWindows.show")
            }
            if showsOther.contains(where: code.contains), !code.contains("OnScreenWindows.") {
                offenders.append("\(name) shows a popover, menu or sheet without OnScreenWindows")
            }
        }
        XCTAssertGreaterThan(scanned, 10, "the scan found too few test sources in \(directory.path)")
        XCTAssertEqual(offenders, [], offenders.joined(separator: "\n"))
    }
}
#endif
