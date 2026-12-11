// OnScreenWindows — the one way a test in this target puts a window on
// screen. A window on screen interrupts whoever is using the Mac, so a test
// that needs one runs only where the run says windows may open:
//
//     AP_WINDOW_TESTS=1 swift test
//
// on a test Mac. Anywhere else (a bare `swift test` on a working laptop) such
// a test skips itself before any window appears. OnScreenWindowsTests checks
// the skip, and that no other test source orders a window front on its own.

#if os(macOS)
import AppKit
import XCTest

enum OnScreenWindows {
    /// The environment variable that lets a run open windows when it is "1".
    static let environmentKey = "AP_WINDOW_TESTS"

    /// True when *environment* lets the run put windows on screen.
    static func mayOpen(in environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment[environmentKey] == "1"
    }

    /// Throws XCTSkip unless *environment* lets the run open windows. Call it
    /// first in a test that shows a window some other way (a popover, a menu).
    static func requireAllowed(in environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        guard mayOpen(in: environment) else {
            throw XCTSkip("this test puts a window on screen; it runs only with \(environmentKey)=1, on a test Mac")
        }
    }

    /// Puts *window* on screen, in front, when the run allows it; otherwise
    /// throws XCTSkip and leaves the window off screen.
    static func show(_ window: NSWindow, in environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        try requireAllowed(in: environment)
        window.orderFrontRegardless()
    }
}
#endif
