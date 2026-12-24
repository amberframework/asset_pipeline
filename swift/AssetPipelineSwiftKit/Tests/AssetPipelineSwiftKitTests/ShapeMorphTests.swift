// ShapeMorphTests — the shared shape and indicator machinery of wave C6b
// (Effects/ShapeMorph.swift, Effects/GlidingIndicator.swift): paths that
// always interpolate, springs built from the motion tokens, the first
// placement unanimated, and the Reduce Motion cross-fade.

import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

/// The element types of *path*, in order.
func pathElementTypes(_ path: CGPath) -> [CGPathElementType] {
    var types: [CGPathElementType] = []
    path.applyWithBlock { types.append($0.pointee.type) }
    return types
}

func assertSpring(_ animation: CAAnimation?, is token: APSKMotionSpring, file: StaticString = #filePath, line: UInt = #line) {
    guard let spring = animation as? CASpringAnimation else {
        XCTFail("expected a CASpringAnimation, got \(String(describing: animation))", file: file, line: line)
        return
    }
    XCTAssertEqual(Double(spring.stiffness), token.stiffness, accuracy: 0.01, file: file, line: line)
    XCTAssertEqual(Double(spring.damping), token.damping, accuracy: 0.01, file: file, line: line)
    XCTAssertEqual(Double(spring.mass), 1, file: file, line: line)
}

final class ShapeMorphTests: XCTestCase {
    override func setUp() {
        super.setUp()
        // Full motion, whatever this Mac is set to (GitHub's Macs reduce it).
        APSKEffectEnvironment.reduceMotionOverride = false
    }

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    func testEveryPathHasTheSameElementSequenceEvenWithSquareCorners() {
        let rect = CGRect(x: 0, y: 0, width: 80, height: 32)
        let expected: [CGPathElementType] = [.moveToPoint, .addLineToPoint, .addCurveToPoint, .addLineToPoint, .addCurveToPoint,
                                             .addLineToPoint, .addCurveToPoint, .addLineToPoint, .addCurveToPoint, .closeSubpath]
        for radii in [APSKCornerRadii.uniform(0), .uniform(16), .sides(leading: 16, trailing: 4), .uniform(400)] {
            XCTAssertEqual(pathElementTypes(APSKShapeMorph.path(in: rect, radii: radii)), expected, "\(radii)")
        }
    }

    func testPathStaysInsideItsRectAndFillsIt() {
        let rect = CGRect(x: 4, y: 2, width: 60, height: 32)
        let path = APSKShapeMorph.path(in: rect, radii: .sides(leading: 16, trailing: 8))
        XCTAssertEqual(path.boundingBoxOfPath.integral, rect)
    }

    func testRadiiClampToHalfTheShortestSide() {
        let clamped = APSKCornerRadii(topLeft: 40, topRight: -3, bottomRight: 10, bottomLeft: 16).clamped(to: CGSize(width: 100, height: 32))
        XCTAssertEqual(clamped, APSKCornerRadii(topLeft: 16, topRight: 0, bottomRight: 10, bottomLeft: 16))
        XCTAssertEqual(APSKCornerRadii.uniform(5), APSKCornerRadii(topLeft: 5, topRight: 5, bottomRight: 5, bottomLeft: 5))
        XCTAssertEqual(APSKCornerRadii.sides(leading: 16, trailing: 4), APSKCornerRadii(topLeft: 16, topRight: 4, bottomRight: 4, bottomLeft: 16))
    }

    func testMorphSetsTheModelPathAndSpringsFromTheShownOne() {
        let layer = CAShapeLayer()
        let rect = CGRect(x: 0, y: 0, width: 80, height: 32)
        let from = APSKShapeMorph.path(in: rect, radii: .uniform(8))
        let to = APSKShapeMorph.path(in: rect, radii: .uniform(16))
        layer.path = from
        APSKShapeMorph.morph(layer, to: to, spring: AssetPipelineMotion.springSnappy, key: "shape", reducesMotion: false)
        XCTAssertEqual(layer.path, to)
        let spring = layer.animation(forKey: "shape") as? CASpringAnimation
        assertSpring(spring, is: AssetPipelineMotion.springSnappy)
        XCTAssertEqual(spring?.keyPath, "path")
        XCTAssertEqual(spring.map { $0.fromValue as! CGPath }, from)
        XCTAssertEqual(spring.map { $0.toValue as! CGPath }, to)
    }

    func testMorphUnderReduceMotionCrossFadesWithoutASpring() {
        let layer = CAShapeLayer()
        let rect = CGRect(x: 0, y: 0, width: 80, height: 32)
        layer.path = APSKShapeMorph.path(in: rect, radii: .uniform(8))
        APSKEffectEnvironment.reduceMotionOverride = true
        let to = APSKShapeMorph.path(in: rect, radii: .uniform(16))
        APSKShapeMorph.morph(layer, to: to, spring: AssetPipelineMotion.springSnappy, key: "shape")
        XCTAssertEqual(layer.path, to)
        XCTAssertNil(layer.animation(forKey: "shape"))
        XCTAssertEqual(layer.animation(forKey: kCATransition)?.duration ?? 0, 0.1, accuracy: 0.0001)
    }

    func testInstantColorRemovesARunningFade() {
        let layer = CAShapeLayer()
        let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        let blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)
        APSKLayerColorFade.set(layer, keyPath: "fillColor", to: red, duration: 0.15, curve: AssetPipelineMotion.easeOut.timingFunction)
        let key = APSKLayerColorFade.animationKey(for: "fillColor")
        let fade = layer.animation(forKey: key) as? CABasicAnimation
        XCTAssertEqual(fade?.duration ?? 0, 0.15, accuracy: 0.0001)
        XCTAssertEqual(fade?.timingFunction, AssetPipelineMotion.easeOut.timingFunction)
        APSKLayerColorFade.set(layer, keyPath: "fillColor", to: blue)
        XCTAssertNil(layer.animation(forKey: key))
        XCTAssertEqual(layer.fillColor, blue)
    }

    // MARK: - Gliding indicator

    func testIndicatorIsPlacedWithoutAnimationAtFirst() {
        let host = CALayer()
        let indicator = APSKGlidingIndicator()
        indicator.install(in: host, below: nil)
        indicator.move(to: CGRect(x: 2, y: 2, width: 60, height: 28), cornerRadius: 14)
        XCTAssertTrue(indicator.isPlaced)
        XCTAssertEqual(indicator.layer.frame, CGRect(x: 2, y: 2, width: 60, height: 28))
        XCTAssertEqual(indicator.layer.cornerRadius, 14)
        XCTAssertNil(indicator.layer.animationKeys())
        XCTAssertNil(host.animation(forKey: kCATransition))
    }

    func testIndicatorGlidesWithSpringSnappy() {
        let host = CALayer()
        let indicator = APSKGlidingIndicator()
        indicator.reducesMotion = { false }
        indicator.install(in: host, below: nil)
        indicator.move(to: CGRect(x: 2, y: 2, width: 60, height: 28), cornerRadius: 14)
        indicator.move(to: CGRect(x: 66, y: 2, width: 80, height: 28), cornerRadius: 14)
        XCTAssertEqual(indicator.layer.frame, CGRect(x: 66, y: 2, width: 80, height: 28))
        for key in [APSKGlidingIndicator.boundsKey, APSKGlidingIndicator.positionKey, APSKGlidingIndicator.cornerRadiusKey] {
            assertSpring(indicator.layer.animation(forKey: key), is: AssetPipelineMotion.springSnappy)
        }
        let position = indicator.layer.animation(forKey: APSKGlidingIndicator.positionKey) as? CABasicAnimation
        XCTAssertEqual((position?.fromValue as? NSValue)?.pointValue, CGPoint(x: 32, y: 16))
        XCTAssertEqual((position?.toValue as? NSValue)?.pointValue, CGPoint(x: 106, y: 16))
    }

    func testIndicatorInstallsBelowTheGivenSibling() {
        let host = CALayer()
        let text = CALayer()
        host.addSublayer(text)
        let indicator = APSKGlidingIndicator()
        indicator.install(in: host, below: text)
        XCTAssertEqual(host.sublayers?.first, indicator.layer)
    }

    func testIndicatorUnderReduceMotionJumpsAndCrossFadesTheHost() {
        let host = CALayer()
        let indicator = APSKGlidingIndicator()
        indicator.install(in: host, below: nil)
        indicator.move(to: CGRect(x: 2, y: 2, width: 60, height: 28), cornerRadius: 14)
        indicator.reducesMotion = { true }
        indicator.move(to: CGRect(x: 66, y: 2, width: 80, height: 28), cornerRadius: 14)
        XCTAssertEqual(indicator.layer.frame, CGRect(x: 66, y: 2, width: 80, height: 28))
        XCTAssertNil(indicator.layer.animationKeys())
        XCTAssertEqual(host.animation(forKey: kCATransition)?.duration ?? 0, 0.1, accuracy: 0.0001)
    }
}
