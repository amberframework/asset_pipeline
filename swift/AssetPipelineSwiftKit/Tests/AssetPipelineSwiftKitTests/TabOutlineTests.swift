// TabOutlineTests — a form section tab's outline (Effects/APSKTabOutline
// .swift): each shape's path, the clamp on a tab narrower than its cut, and
// the surface taking the outline as its shape so its drop shadows are cast
// from the outline instead of being clipped away.

import CoreGraphics
import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

final class TabOutlineTests: XCTestCase {
    private let size = CGSize(width: 120, height: 30)

    func testTheAngledTabSlantsItsRightEdgeDownSixteenPoints() {
        let path = APSKTabOutline.path(kind: .angled, size: size, yDown: true)
        XCTAssertTrue(path.contains(CGPoint(x: 100, y: 2)))
        // Past the slant at the top, inside it at the bottom.
        XCTAssertFalse(path.contains(CGPoint(x: 115, y: 2)))
        XCTAssertTrue(path.contains(CGPoint(x: 115, y: 28)))
    }

    func testTheAngledSlantFlipsWithAYUpLayer() {
        let path = APSKTabOutline.path(kind: .angled, size: size, yDown: false)
        // In a y-up layer the top of the screen is the larger y.
        XCTAssertFalse(path.contains(CGPoint(x: 115, y: 28)))
        XCTAssertTrue(path.contains(CGPoint(x: 115, y: 2)))
    }

    func testTheNotchedTabCutsEveryCorner() {
        let path = APSKTabOutline.path(kind: .notched, size: size, yDown: true)
        for corner in [CGPoint(x: 1, y: 1), CGPoint(x: 119, y: 1), CGPoint(x: 1, y: 29), CGPoint(x: 119, y: 29)] {
            XCTAssertFalse(path.contains(corner), "\(corner)")
        }
        XCTAssertTrue(path.contains(CGPoint(x: 60, y: 15)))
    }

    func testTheRoundedTabRoundsOnlyItsTopCorners() {
        let path = APSKTabOutline.path(kind: .rounded, size: size, yDown: true)
        XCTAssertFalse(path.contains(CGPoint(x: 0.5, y: 0.5)))
        XCTAssertTrue(path.contains(CGPoint(x: 0.5, y: 29.5)))
    }

    func testACutIsClampedToHalfANarrowTab() {
        let narrow = CGSize(width: 10, height: 30)
        let angled = APSKTabOutline.path(kind: .angled, size: narrow, yDown: true)
        XCTAssertEqual(angled.boundingBoxOfPath.width, 10, accuracy: 0.001)
        XCTAssertTrue(angled.contains(CGPoint(x: 2, y: 2)))
        let notched = APSKTabOutline.path(kind: .notched, size: CGSize(width: 8, height: 8), yDown: true)
        XCTAssertTrue(notched.contains(CGPoint(x: 4, y: 4)))
    }

    func testTheSurfaceCastsItsDropShadowFromTheOutline() {
        let host = CALayer()
        host.frame = CGRect(origin: .zero, size: size)
        let style = APSKSurfaceStyle.style(on: host, creating: true)!
        style.setFill(CGColor(gray: 0.8, alpha: 0.5))
        style.addDropShadow(.init(color: CGColor(gray: 0, alpha: 0.4), offset: CGSize(width: 0, height: 1), radius: 2))
        XCTAssertNotNil(APSKTabOutline.install(on: host, kind: .angled))
        let shadow = style.listOfDropShadows[0].layer
        XCTAssertFalse(shadow.shadowPath!.contains(CGPoint(x: 115, y: APSKEffectGeometry.isYDown(in: host) ? 2 : 28)))
        XCTAssertNotNil(style.fill.mask)
        XCTAssertNil(host.mask, "the tab's content is not clipped")
        XCTAssertEqual(APSKTabOutline.outline(on: host)?.kind, .angled)
    }

    func testAFlushTabKeepsTheRoundedRectangle() {
        let host = CALayer()
        host.frame = CGRect(origin: .zero, size: size)
        let style = APSKSurfaceStyle.style(on: host, creating: true)!
        style.setFill(CGColor(gray: 0.8, alpha: 1))
        APSKTabOutline.install(on: host, kind: .flush)
        XCTAssertNil(style.outline)
        XCTAssertNil(style.fill.mask)
    }

    func testALayerWithNoSurfaceTakesNoOutline() {
        let host = CALayer()
        host.frame = CGRect(origin: .zero, size: size)
        XCTAssertNil(APSKTabOutline.install(on: host, kind: .notched))
        XCTAssertNil(APSKTabOutline.outline(on: host))
    }
}
