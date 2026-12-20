// IconLayerTests — the generated icon paths (Icons/APSKIcons.swift) and the
// layer that draws them (Icons/APSKIconLayer.swift).

import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

final class IconLayerTests: XCTestCase {

    func testEveryIconHasElementsAndOneSubpathPerStroke() {
        XCTAssertEqual(APSKIconName.allCases.count, 60)
        XCTAssertEqual(APSKIcons.count, 60)
        for name in APSKIconName.allCases {
            let glyph = APSKIcons.glyph(name)
            XCTAssertFalse(glyph.elements.isEmpty, "\(name) has no elements")
            for element in glyph.elements where element.role.isStroked {
                var moves = 0
                element.path.applyWithBlock { pointer in
                    if pointer.pointee.type == .moveToPoint { moves += 1 }
                }
                XCTAssertEqual(moves, 1, "\(name) has a stroked element with \(moves) subpaths")
            }
        }
    }

    func testLayoutAndPropertyChangesNeverAnimate() {
        let icon = APSKIconLayer(iconName: .success)
        icon.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        icon.layoutIfNeeded()
        let keys = ["bounds", "position", "path", "lineWidth", "strokeEnd", "fillColor", "strokeColor", "opacity"]
        for case let layer as CAShapeLayer in icon.sublayers ?? [] {
            for key in keys {
                // An NSNull entry in `actions` turns the implicit animation off.
XCTAssertTrue(layer.actions?[key] is NSNull, "\(key) would animate implicitly")
XCTAssertNil(layer.action(forKey: key), "\(key) would animate implicitly")
            }
        }
    }

    func testFilledVariantFillsTheBodyAndRecolorsTheDetails() {
        let icon = APSKIconLayer(iconName: .success)
        icon.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        icon.tintColor = CGColor(gray: 0, alpha: 1)
        icon.onFillColor = CGColor(gray: 1, alpha: 1)
        let layers = (icon.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
        XCTAssertEqual(layers.count, 2)
        XCTAssertEqual(layers[0].fillColor?.alpha, 0)
        icon.setFilled(true, duration: 0.24, timing: CAMediaTimingFunction(name: .easeInEaseOut), reduceMotion: false)
        XCTAssertEqual(layers[0].fillColor?.alpha, 1)
        XCTAssertEqual(layers[1].strokeColor, CGColor(gray: 1, alpha: 1))
        let fill = layers[0].animation(forKey: "apsk.icon.fillColor") as? CABasicAnimation
        XCTAssertEqual(fill?.duration, 0.24)
        icon.setFilled(false, duration: 0.24, timing: CAMediaTimingFunction(name: .easeInEaseOut), reduceMotion: true)
        let fade = layers[0].animation(forKey: "apsk.icon.fillColor") as? CABasicAnimation
        XCTAssertEqual(fade?.duration, 0.150)
    }

    func testDrawInAnimatesEveryStrokeOrFadesUnderReduceMotion() {
        let icon = APSKIconLayer(iconName: .add)
        icon.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        icon.drawIn(duration: 0.24, timing: CAMediaTimingFunction(name: .easeInEaseOut), reduceMotion: false)
        let layers = (icon.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
        XCTAssertEqual(layers.count, 2)
        for layer in layers {
            XCTAssertNotNil(layer.animation(forKey: "apsk.icon.drawIn"))
        }
        let calm = APSKIconLayer(iconName: .add)
        calm.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        calm.drawIn(duration: 0.24, timing: CAMediaTimingFunction(name: .easeInEaseOut), reduceMotion: true)
        XCTAssertEqual((calm.animation(forKey: "apsk.icon.drawIn") as? CABasicAnimation)?.duration, 0.150)
    }

    func testPathsDrawUprightInPlainAndFlippedHosts() {
        // The arrow-down tip (y 18.5 on the y-down grid) must sit near the
        // bottom of the icon on screen in both hosts.
        func tipScreenY(flippedHost: Bool) -> CGFloat {
            let icon = APSKIconLayer(iconName: .arrowDown)
            icon.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
            let host = CALayer()
            host.isGeometryFlipped = flippedHost
            host.frame = icon.frame
            host.addSublayer(icon)
            icon.layoutIfNeeded()
            let stem = (icon.sublayers?.first as? CAShapeLayer)?.path
            let box = stem?.boundingBoxOfPath ?? .zero
            // In a y-up host the tip is the path's lowest y; in a y-down one, its highest.
            return flippedHost ? box.maxY : 24 - box.minY
        }
        #if os(macOS)
        XCTAssertEqual(tipScreenY(flippedHost: false), 18.5, accuracy: 0.01)
        XCTAssertEqual(tipScreenY(flippedHost: true), 18.5, accuracy: 0.01)
        #endif
    }
}
