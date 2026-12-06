import XCTest
import QuartzCore
@testable import AssetPipelineSwiftKit

/// A view's surface style (`SurfaceStyle.swift`): which layers it draws
/// with, their order, and that each is sized from the host's frame and laid
/// out again only when that frame changes. Layers only; no window opens.
final class SurfaceStyleTests: XCTestCase {
    private let black = CGColor(gray: 0, alpha: 0.4)
    private let white = CGColor(gray: 1, alpha: 0.2)

    private func host(width: CGFloat = 200, height: CGFloat = 80, radius: CGFloat = 12) -> CALayer {
        let layer = CALayer()
        layer.frame = CGRect(x: 0, y: 0, width: width, height: height)
        layer.cornerRadius = radius
        layer.contentsScale = 2
        return layer
    }

    func testAHostWithNoStyleHoldsNoSurface() {
        let layer = host()
        XCTAssertNil(APSKSurfaceStyle.style(on: layer, creating: false))
        XCTAssertNil(layer.sublayers)
    }

    func testTheSurfaceSitsUnderTheHostsContent() {
        let layer = host()
        let content = CALayer()
        layer.addSublayer(content)
        let style = APSKSurfaceStyle.style(on: layer, creating: true)!
        XCTAssertTrue(layer.sublayers?.first === style.surface)
        XCTAssertTrue(layer.sublayers?.last === content)
        XCTAssertTrue(APSKSurfaceStyle.style(on: layer, creating: true) === style)
    }

    func testLayersStackDropShadowsThenFillThenGradientThenInnerShadows() {
        let layer = host()
        let style = APSKSurfaceStyle.style(on: layer, creating: true)!
        style.setFill(black)
        style.setGradient(colors: [white, black], locations: [0, 1], angleDegrees: 180)
        style.addDropShadow(.init(color: black, offset: CGSize(width: 0, height: 2), radius: 3))
        style.addInnerShadow(.init(color: white, offset: CGSize(width: 0, height: 1), radius: 0))
        XCTAssertEqual(style.drawnLayerCount, 4)
        let order = style.surface.sublayers ?? []
        XCTAssertTrue(order[0] === style.listOfDropShadows[0].layer)
        XCTAssertTrue(order[1] === style.fill)
        XCTAssertTrue(order[2] === style.gradient)
        XCTAssertTrue(order[3] === style.innerClip)
    }

    func testEveryPieceIsSizedFromTheHostsFrameAndCorner() {
        let layer = host()
        let style = APSKSurfaceStyle.style(on: layer, creating: true)!
        style.setFill(black)
        style.setGradient(colors: [white, black], locations: [0, 1], angleDegrees: 180)
        style.addDropShadow(.init(color: black, offset: CGSize(width: 1, height: 2), radius: 3))
        style.addInnerShadow(.init(color: white, offset: CGSize(width: 0, height: 1), radius: 1))
        let local = CGRect(x: 0, y: 0, width: 200, height: 80)
        XCTAssertEqual(style.fill.frame, local)
        XCTAssertEqual(style.fill.cornerRadius, 12)
        XCTAssertEqual(style.gradient?.frame, local)
        XCTAssertEqual(style.gradient?.cornerRadius, 12)
        let drop = style.listOfDropShadows[0].layer
        XCTAssertEqual(drop.shadowPath?.boundingBox, local)
        XCTAssertEqual(drop.shadowRadius, 3)
        // An unflipped layer counts +y up, so 2 points down on screen is -2.
        XCTAssertEqual(drop.shadowOffset, CGSize(width: 1, height: -2))
        let inner = style.listOfInnerShadows[0].layer
        XCTAssertEqual(inner.frame, local)
        XCTAssertNotNil(inner.contents)
        XCTAssertTrue(style.innerClip.masksToBounds)
    }

    func testAResizeLaysThePiecesOutAgainAndAnUnchangedFrameKeepsTheImage() {
        let layer = host()
        let style = APSKSurfaceStyle.style(on: layer, creating: true)!
        style.addDropShadow(.init(color: black, offset: .zero, radius: 3))
        style.addInnerShadow(.init(color: white, offset: CGSize(width: 0, height: 1), radius: 1))
        let inner = style.listOfInnerShadows[0].layer
        let firstImage = inner.contents as AnyObject
        // The same size again: the rendered shadow is reused.
        layer.bounds = CGRect(x: 0, y: 0, width: 200, height: 80)
        XCTAssertTrue((inner.contents as AnyObject) === firstImage)
        layer.bounds = CGRect(x: 0, y: 0, width: 300, height: 100)
        XCTAssertEqual(style.listOfDropShadows[0].layer.shadowPath?.boundingBox, CGRect(x: 0, y: 0, width: 300, height: 100))
        XCTAssertEqual(inner.frame.size, CGSize(width: 300, height: 100))
        XCTAssertFalse((inner.contents as AnyObject) === firstImage)
    }

    func testADropShadowIsCutOutUnderATranslucentFillOnly() {
        let translucent = host()
        let style = APSKSurfaceStyle.style(on: translucent, creating: true)!
        style.setFill(CGColor(gray: 1, alpha: 0.5))
        style.addDropShadow(.init(color: black, offset: CGSize(width: 0, height: 2), radius: 3))
        let mask = style.listOfDropShadows[0].layer.mask as? CAShapeLayer
        XCTAssertNotNil(mask)
        XCTAssertEqual(mask?.fillRule, .evenOdd)
        // The middle of the shape is cut out; a point just outside it is kept.
        XCTAssertEqual(mask?.path?.contains(CGPoint(x: 100, y: 40), using: .evenOdd), false)
        XCTAssertEqual(mask?.path?.contains(CGPoint(x: -4, y: 40), using: .evenOdd), true)

        let bare = host()
        let bareStyle = APSKSurfaceStyle.style(on: bare, creating: true)!
        bareStyle.addDropShadow(.init(color: black, offset: .zero, radius: 3))
        XCTAssertNotNil(bareStyle.listOfDropShadows[0].layer.mask)

        let opaque = host()
        let opaqueStyle = APSKSurfaceStyle.style(on: opaque, creating: true)!
        opaqueStyle.addDropShadow(.init(color: black, offset: .zero, radius: 3))
        opaqueStyle.setFill(CGColor(gray: 1, alpha: 1))
        XCTAssertNil(opaqueStyle.listOfDropShadows[0].layer.mask)
    }

    func testTheGradientLineFollowsTheCSSAngle() {
        // 180 degrees runs top to bottom on screen: from y = 1 to y = 0 in a y-up layer.
        let down = APSKSurfaceDrawing.gradientLine(angleDegrees: 180, yDown: false)
        XCTAssertEqual(down.start.y, 1, accuracy: 0.0001)
        XCTAssertEqual(down.end.y, 0, accuracy: 0.0001)
        XCTAssertEqual(down.start.x, 0.5, accuracy: 0.0001)
        // The same line in a y-down layer starts at y = 0.
        let flipped = APSKSurfaceDrawing.gradientLine(angleDegrees: 180, yDown: true)
        XCTAssertEqual(flipped.start.y, 0, accuracy: 0.0001)
        // 90 degrees runs left to right.
        let across = APSKSurfaceDrawing.gradientLine(angleDegrees: 90, yDown: false)
        XCTAssertEqual(across.start.x, 0, accuracy: 0.0001)
        XCTAssertEqual(across.end.x, 1, accuracy: 0.0001)
    }

    func testTheLitButtonAndSurfaceStylesShareOneInnerShadowCache() {
        APSKSurfaceDrawing.innerShadowCache = [:]
        _ = APSKLitButton.insetShadowImage(size: CGSize(width: 120, height: 40), radius: 10, scale: 2)
        XCTAssertEqual(APSKSurfaceDrawing.innerShadowCache.count, 1)
        XCTAssertEqual(APSKLitButton.insetShadowCache.count, 1)
    }
}
