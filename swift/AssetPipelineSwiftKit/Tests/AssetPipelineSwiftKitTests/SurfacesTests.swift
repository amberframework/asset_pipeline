// SurfacesTests — the surfaces wave (BUILD_PLAN C5): the frosted material
// behind a view (rows 08 and 61), the app-wide corner shape (rows 14 and
// 57), the background pattern tiles (row 43) and the avatar photo pipeline
// with its face detection off the main thread (row 45).

import XCTest
import QuartzCore
@testable import AssetPipelineSwiftKit

#if canImport(UIKit)
import UIKit
private typealias HostView = UIView
#elseif canImport(AppKit)
import AppKit
private typealias HostView = NSView
#endif

final class SurfacesTests: XCTestCase {
    private static let portraitPath = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("spec/fixtures/images/avatar_portrait.jpg").path

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        APSKCornerShape.current = .squircle
        super.tearDown()
    }

    private func makeHost(cornerRadius: CGFloat = 16) -> (HostView, CALayer) {
        let host = HostView(frame: CGRect(x: 0, y: 0, width: 240, height: 120))
        #if canImport(AppKit) && !canImport(UIKit)
        host.wantsLayer = true
        #endif
        let layer = apskBackingLayer(of: host)!
        layer.cornerRadius = cornerRadius
        return (host, layer)
    }

    private func frosted(system: Bool, edge: Bool = true) -> APSKFrostedMaterial {
        APSKFrostedMaterial(thickness: .thin, prefersSystemGlass: system, appleRole: 1, hasEdge: edge,
                            appearDuration: 0.15,
                            appearTiming: CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1),
                            reducedMotionDuration: 0.1)
    }

    // MARK: - Frosted material

    func testFrostedMaterialSitsBehindTheContentAtTheHostsSize() {
        let (host, layer) = makeHost()
        let content = HostView(frame: .zero)
        host.addSubview(content)
        let effect = frosted(system: false)
        APSKEffectHost.attach(effect, named: "frosted-material", to: layer)
        let material = try! XCTUnwrap(effect.materialView)
        XCTAssertTrue(host.subviews.first === material)
        XCTAssertEqual(material.frame, host.bounds)
        XCTAssertEqual(apskBackingLayer(of: material)?.cornerRadius, 16)
        XCTAssertEqual(apskBackingLayer(of: material)?.cornerCurve, .continuous)
    }

    func testFrostedMaterialCarriesItsFaintEdgeAndCanDropIt() {
        let (_, layer) = makeHost()
        let withEdge = frosted(system: false)
        APSKEffectHost.attach(withEdge, named: "frosted-material", to: layer)
        let edgeView = try! XCTUnwrap(withEdge.materialView as? APSKFrostedMaterialEffectView)
        edgeView.updateEdge()
        XCTAssertEqual(apskBackingLayer(of: edgeView)?.borderWidth, 1)

        let (_, plainLayer) = makeHost()
        let withoutEdge = frosted(system: false, edge: false)
        APSKEffectHost.attach(withoutEdge, named: "frosted-material", to: plainLayer)
        let plainView = try! XCTUnwrap(withoutEdge.materialView as? APSKFrostedMaterialEffectView)
        plainView.updateEdge()
        XCTAssertEqual(apskBackingLayer(of: plainView)?.borderWidth, 0)
    }

    func testFrostedMaterialUsesLiquidGlassWhereTheOSHasIt() {
        let (_, layer) = makeHost()
        let effect = frosted(system: true)
        APSKEffectHost.attach(effect, named: "frosted-material", to: layer)
        if #available(macOS 26.0, iOS 26.0, *) {
            XCTAssertTrue(effect.isSystemGlass)
        } else {
            XCTAssertFalse(effect.isSystemGlass)
        }
    }

    func testFrostedMaterialFadesInOnTheAppearTokenAndCrossFadesUnderReduceMotion() {
        APSKEffectEnvironment.reduceMotionOverride = false
        let (_, layer) = makeHost()
        let effect = frosted(system: false)
        APSKEffectHost.attach(effect, named: "frosted-material", to: layer)
        let fade = try! XCTUnwrap(apskBackingLayer(of: effect.materialView!)?.animation(forKey: APSKFrostedMaterial.appearAnimationKey) as? CABasicAnimation)
        XCTAssertEqual(fade.duration, 0.15, accuracy: 0.0001)
        XCTAssertEqual(fade.timingFunction, CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1))

        APSKEffectEnvironment.reduceMotionOverride = true
        let (_, reducedLayer) = makeHost()
        let reduced = frosted(system: false)
        APSKEffectHost.attach(reduced, named: "frosted-material", to: reducedLayer)
        let crossFade = try! XCTUnwrap(apskBackingLayer(of: reduced.materialView!)?.animation(forKey: APSKFrostedMaterial.appearAnimationKey) as? CABasicAnimation)
        XCTAssertEqual(crossFade.duration, 0.1, accuracy: 0.0001)
    }

    func testDetachRemovesTheMaterialView() {
        let (host, layer) = makeHost()
        APSKEffectHost.attach(frosted(system: false), named: "frosted-material", to: layer)
        XCTAssertEqual(host.subviews.count, 1)
        APSKEffectHost.detachAll(from: layer)
        XCTAssertTrue(host.subviews.isEmpty)
    }

    // MARK: - Corner shape

    func testCornerShapeDefaultsToTheContinuousCurveAndCrystalCanSetRound() {
        XCTAssertEqual(apskCornerShape(), APSKCornerShapeKind.squircle.rawValue)
        XCTAssertEqual(APSKCornerShape.layerCornerCurve, .continuous)
        apskSetCornerShape(APSKCornerShapeKind.round.rawValue)
        XCTAssertEqual(APSKCornerShape.layerCornerCurve, .circular)
        XCTAssertEqual(apskCornerShape(), APSKCornerShapeKind.round.rawValue)
    }

    // MARK: - Background pattern

    private func pattern(_ shape: APSKBackgroundPattern.Shape, cell: CGFloat, mark: CGFloat) -> APSKBackgroundPattern {
        APSKBackgroundPattern(shape: shape, cellSize: cell, markWidth: mark, ink: CGColor(gray: 0.5, alpha: 0.22), isTopDown: true)
    }

    func testEachPatternTilesAtTheSizeTheCSSRepeatsAt() {
        XCTAssertEqual(pattern(.grid, cell: 24, mark: 1).tile().size, CGSize(width: 24, height: 24))
        XCTAssertEqual(pattern(.dots, cell: 20, mark: 3).tile().size, CGSize(width: 20, height: 20))
        let stripes = pattern(.stripes, cell: 16, mark: 8).tile().size
        XCTAssertEqual(stripes.width, 16 * 2.0.squareRoot(), accuracy: 0.0001)
        XCTAssertEqual(pattern(.checkerboard, cell: 16, mark: 1).tile().size, CGSize(width: 32, height: 32))
    }

    func testTheCheckerboardFillsHalfItsTile() {
        let tile = pattern(.checkerboard, cell: 8, mark: 1).tile()
        let inked = Self.inkedFraction(of: tile)
        XCTAssertEqual(inked, 0.5, accuracy: 0.02)
    }

    func testTheDotsFillOnlyTheirCircles() {
        let tile = pattern(.dots, cell: 20, mark: 4).tile()
        let expected = Double.pi * 2 * 2 / (20 * 20)
        XCTAssertEqual(Self.inkedFraction(of: tile), expected, accuracy: 0.02)
    }

    func testThePatternLayerSitsBehindTheContentWithAPatternColor() {
        let layer = CALayer()
        layer.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        let content = CALayer()
        layer.addSublayer(content)
        let effect = pattern(.grid, cell: 24, mark: 1)
        APSKEffectHost.attach(effect, named: "background-pattern", to: layer)
        let tiled = try! XCTUnwrap(effect.patternLayer)
        XCTAssertTrue(layer.sublayers?.first === tiled)
        XCTAssertNotNil(tiled.backgroundColor)
        XCTAssertEqual(tiled.frame, layer.bounds)
        APSKEffectHost.detachAll(from: layer)
        XCTAssertNil(tiled.superlayer)
    }

    /// The share of the tile's pixels that carry ink, drawn at 1x.
    private static func inkedFraction(of tile: APSKBackgroundPattern.Tile) -> Double {
        let width = Int(tile.size.width.rounded(.up))
        let height = Int(tile.size.height.rounded(.up))
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        tile.draw(context)
        let pixels = context.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var inked = 0
        for index in 0..<(width * height) where pixels[index * 4 + 3] > 20 {
            inked += 1
        }
        return Double(inked) / Double(width * height)
    }

    // MARK: - Avatar photo

    func testAvatarDecodingAndDetectionRefuseTheMainThread() {
        XCTAssertTrue(Thread.isMainThread)
        let refusedBefore = APSKAvatarPhotoStats.refusedOnMainCount
        XCTAssertNil(APSKAvatarPhoto.load(path: Self.portraitPath, maxPixels: 512, detectFaces: true))
        XCTAssertEqual(APSKAvatarPhotoStats.refusedOnMainCount, refusedBefore + 1)
    }

    func testAvatarFindsTheFaceInTheRightThirdOfThePortraitOffTheMainThread() {
        let done = expectation(description: "loaded off the main thread")
        var loaded: APSKAvatarPhoto.Loaded?
        var cropped: CGImage?
        DispatchQueue.global(qos: .userInitiated).async {
            loaded = APSKAvatarPhoto.load(path: Self.portraitPath, maxPixels: 900, detectFaces: true)
            if let image = loaded?.image {
                cropped = APSKAvatarPhoto.crop(image, x: 500, y: 0, side: 300)
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 20)
        let result = try! XCTUnwrap(loaded)
        XCTAssertGreaterThanOrEqual(result.faceCount, 1)
        let face = try! XCTUnwrap(result.largestFace)
        XCTAssertGreaterThan(face.midX / CGFloat(result.image.width), 0.6)
        XCTAssertLessThan(face.midY / CGFloat(result.image.height), 0.5)
        XCTAssertEqual(cropped?.width, 300)
        XCTAssertEqual(cropped?.height, 300)
    }

    func testAvatarViewShowsInitialsThenFadesThePhotoIn() {
        APSKEffectEnvironment.reduceMotionOverride = false
        let view = APSKAvatarPhoto.makeView(diameter: 48, initials: "AL", fill: CGColor(gray: 0.5, alpha: 1))
        XCTAssertFalse(APSKAvatarPhoto.showsPhoto(view))
        let image = Self.solidImage(side: 96)
        APSKAvatarPhoto.show(image, on: view, fadeDuration: 0.15,
                             timing: CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1), reducedDuration: 0.1)
        XCTAssertTrue(APSKAvatarPhoto.showsPhoto(view))
        let photo = try! XCTUnwrap(apskBackingLayer(of: view)?.sublayers?.first { $0.name == APSKAvatarPhoto.photoLayerName })
        let fade = try! XCTUnwrap(photo.animation(forKey: APSKAvatarPhoto.fadeAnimationKey) as? CABasicAnimation)
        XCTAssertEqual(fade.duration, 0.15, accuracy: 0.0001)
        XCTAssertEqual(apskBackingLayer(of: view)?.cornerRadius, 24)
        XCTAssertEqual(apskBackingLayer(of: view)?.cornerCurve, .circular)
    }

    private static func solidImage(side: Int) -> CGImage {
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()!
    }
}
