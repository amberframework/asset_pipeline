// DisplayTickleOverrideTests — no view class in SwiftKit overrides AppKit's
// display-request methods. When any view class overrides `needsDisplay` or
// `setNeedsDisplay:`, AppKit's display pass walks the whole view tree that
// holds one (`_recursiveGainedDescendantThatOverridesNeedsDisplay`, then
// `-[NSView _recursiveTickleNeedsDisplay]`) on each commit: on PR #63
// that cost every press about 0.6 to 0.9 ms (tap-latency lane, m4-mini-02).
// Windowless: it reads the Objective-C runtime and SwiftKit's sources (a
// generic view class is not listed in the runtime until it is used).

import XCTest
import ObjectiveC
@testable import AssetPipelineSwiftKit
#if os(macOS)
import AppKit

final class DisplayTickleOverrideTests: XCTestCase {
    /// The selectors AppKit's display pass treats as overridden display
    /// requests, and the layout and constraint requests beside them, which
    /// SwiftKit also leaves to AppKit.
    private static let displayRequestSelectors = [
        "needsDisplay", "setNeedsDisplay:", "setNeedsDisplayInRect:",
        "needsLayout", "setNeedsLayout:", "needsUpdateConstraints", "setNeedsUpdateConstraints:",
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

    /// The runtime lists no generic class, so SwiftKit has none that is a
    /// view: the scan above then sees every view class.
    func testSwiftKitHasNoGenericViewClass() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let generic = try NSRegularExpression(pattern: #"class\s+\w+\s*<[^>]*>\s*:\s*NS\w*View\b"#)
        var files = 0
        var offenders: [String] = []
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let url as URL in walker where url.pathExtension == "swift" {
            files += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            if generic.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                offenders.append(url.lastPathComponent)
            }
        }
        XCTAssertGreaterThan(files, 10, "the scan reads SwiftKit's sources")
        XCTAssertEqual(offenders, [])
    }
}
#endif
