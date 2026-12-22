import XCTest
@testable import AssetPipelineSwiftKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

final class PatchMotionTests: XCTestCase {
    @MainActor func testTransitionKeysAndReducedForms() throws {
        let root = APSKPlatformView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        _ = root.componentLayer
        let old = CGRect(x: 5, y: 7, width: 10, height: 10)
        XCTAssertNil(PatchMotion(rawValue: 5))
        for kind in PatchMotion.allCases where kind != .removed {
            for reduced in [false, true] {
                let target = APSKPlatformView(frame: CGRect(x: 20, y: 25, width: 10, height: 10))
                root.addSubview(target)
                kind.animate(target, in: root, from: old, seconds: 0.125, reduced: reduced)
                let layer = target.componentLayer
                if reduced || kind == .propertyChanged {
                    XCTAssertEqual(layer.animation(forKey: kCATransition)?.duration, 0.125)
                    XCTAssertNil(layer.animation(forKey: "transform.translation.y"))
                    XCTAssertNil(layer.animation(forKey: "transform.translation.x"))
                } else if kind == .moved {
                    XCTAssertNotNil(layer.animation(forKey: "transform.translation.x"))
                    XCTAssertNotNil(layer.animation(forKey: "transform.translation.y"))
                } else {
                    XCTAssertEqual(layer.animation(forKey: "opacity")?.duration, 0.125)
                    XCTAssertNotNil(layer.animation(forKey: kind == .inserted ? "transform.translation.y" : "transform.translation.x"))
                }
                target.removeFromSuperview()
            }
        }
    }

    @MainActor func testRemovalFinishesBeforeRelease() async {
        let root = APSKPlatformView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        _ = root.componentLayer
        for reduced in [false, true] {
            let target = APSKPlatformView(frame: root.bounds)
            var finished = false
            XCTAssertNil(target.superview)
            PatchMotion.removed.animate(target, in: root, from: root.bounds, seconds: 0.015, reduced: reduced) {
                XCTAssertNil(target.superview)
                finished = true
            }
            XCTAssertNotNil(target.superview)
            XCTAssertFalse(finished)
            XCTAssertNotNil(target.componentLayer.animation(forKey: "opacity"))
            try? await Task.sleep(nanoseconds: 150_000_000)
            XCTAssertTrue(finished)
            XCTAssertNil(target.superview)
        }
    }
}
