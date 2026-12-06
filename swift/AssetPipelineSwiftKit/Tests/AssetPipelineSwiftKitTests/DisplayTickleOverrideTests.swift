// DisplayTickleOverrideTests — no view class in SwiftKit overrides AppKit's
// display-request methods. When any view class overrides `needsDisplay` or
// `setNeedsDisplay:`, AppKit's display pass walks every window's whole view
// tree (`-[NSView _recursiveTickleNeedsDisplay]`) on each commit: on PR #63
// that cost every press about 0.6 to 0.9 ms (tap-latency lane, m4-mini-02).
// Windowless: it reads the Objective-C runtime only.

import XCTest
import ObjectiveC
@testable import AssetPipelineSwiftKit
#if os(macOS)
import AppKit

final class DisplayTickleOverrideTests: XCTestCase {
    /// The selectors AppKit's display pass treats as overridden display
    /// requests.
    private static let displayRequestSelectors = [
        "needsDisplay", "setNeedsDisplay:", "setNeedsDisplayInRect:",
    ].map { NSSelectorFromString($0) }

    func testNoSwiftKitViewOverridesTheDisplayRequests() throws {
        let imageName = try XCTUnwrap(class_getImageName(APSKWrappingLabelField.self))
        var count: UInt32 = 0
        let names = try XCTUnwrap(objc_copyClassNamesForImage(imageName, &count))
        defer { free(names) }
        var views = 0
        var offenders: [String] = []
        for index in 0..<Int(count) {
            guard let cls = objc_getClass(names[index]) as? AnyClass, cls.isSubclass(of: NSView.self) else { continue }
            views += 1
            // The nearest superclass from outside SwiftKit (AppKit's).
            var outside: AnyClass? = class_getSuperclass(cls)
            while let candidate = outside, let image = class_getImageName(candidate), strcmp(image, imageName) == 0 {
                outside = class_getSuperclass(candidate)
            }
            guard let appKitClass = outside else { continue }
            for selector in Self.displayRequestSelectors
            where class_getMethodImplementation(cls, selector) != class_getMethodImplementation(appKitClass, selector) {
                offenders.append("\(NSStringFromClass(cls)) \(NSStringFromSelector(selector))")
            }
        }
        XCTAssertGreaterThan(views, 10, "the scan sees SwiftKit's view classes")
        XCTAssertEqual(offenders, [], "a display-request override makes AppKit tickle every view on each display pass")
    }
}
#endif
