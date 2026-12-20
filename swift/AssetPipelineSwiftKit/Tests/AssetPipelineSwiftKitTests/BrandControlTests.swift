import XCTest
@testable import AssetPipelineSwiftKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

final class BrandControlTests: XCTestCase {
    @MainActor func testSubmissionUsesTheForegroundOfItsCurrentSurface() {
        let button = BrandButton("Save", role: "primary") {}
        XCTAssertEqual(button.tint, "terminal")
        button.phase = "busy"
        XCTAssertEqual(button.tint, "terminal")
        button.phase = "error"
        XCTAssertEqual(button.tint, "white")
        button.phase = "success"
        XCTAssertEqual(button.tint, "done")
        button.phase = ""
        XCTAssertEqual(button.tint, "terminal")
    }

    @MainActor func testSidebarHoverKeepsTextReadableOnTheSelectedFill() {
        let button = BrandButton("All", icon: "paw", role: "sidebar") {}
        XCTAssertEqual(button.tint, "soft")
        button.chosen = true
        XCTAssertEqual(button.tint, "link")
        button.hovering = true
        XCTAssertEqual(button.tint, "link")
        XCTAssertEqual(button.iconTint, "hover")
        button.isEnabled = false
        XCTAssertEqual(button.tint, "muted")
        XCTAssertEqual(button.iconTint, "muted")
        button.hovering = false
        button.isEnabled = true
        XCTAssertEqual(button.tint, "link")
    }

    @MainActor func testShimmerHasAVisibleRestingHighlight() throws {
        let surface = BrandSurface("skeleton")
        XCTAssertNil(surface.componentLayer.sublayers?.first as? CAGradientLayer)
        surface.shimmer()
        let band = try XCTUnwrap(surface.componentLayer.sublayers?.first as? CAGradientLayer)
        XCTAssertEqual(band.locations, [0, 0.25, 0.75])
        XCTAssertEqual(band.animation(forKey: "shimmer") != nil, !ComponentStyle.reduced)
    }

    @MainActor func testOnlyTheTopRowReservesSpaceForTheFold() throws {
        let paint = NativeTheme.Paint(r: 0, g: 0, b: 0, a: 1)
        let palette = NativeTheme.Palette(canvas: paint, panel: paint, raised: paint, field: paint,
            ink: paint, secondary: paint, muted: paint, inverse: paint, link: paint, line: paint,
            border: paint, error: paint, focus: nil, primary: nil, pressed: nil, selection: nil)
        let original = NativeTheme.current
        defer { NativeTheme.current = original }
        NativeTheme.current = NativeTheme(light: palette, dark: palette, componentPalette: nil,
            durations: nil, steps: [0, 4, 8, 12, 16, 24, 32], interfaceFace: "", displayFace: "",
            bodySize: 14, displaySize: 24, fieldRadius: 10, cardRadius: 14, surfaceRadius: 16,
            inset: 16, gap: 8, padding: 12, raised: [], floating: [], overlay: [])
        for folded in [false, true] {
            let json = """
            {"kind":"Card","role":"Default","flexible":false,"fill":false,"folded":\(folded)}
            """
            let spec = try JSONDecoder().decode(ComponentOptions.self, from: Data(json.utf8))
            let rows = [BrandLayout.stack([BrandSurface()]), BrandLayout.stack([BrandSurface()])]
            let body = BrandLayout.stack(rows, vertical: true, alignment: "Fill")
            let card = BrandLayout.card(spec, body, token: 0)
            XCTAssertTrue(body.superview === card)
            #if os(macOS)
            XCTAssertEqual(rows[0].edgeInsets.right, folded ? 16 : 0)
            XCTAssertEqual(rows[1].edgeInsets.right, 0)
            #else
            XCTAssertEqual(rows[0].isLayoutMarginsRelativeArrangement, folded)
            if folded { XCTAssertEqual(rows[0].layoutMargins.right, 16) }
            XCTAssertFalse(rows[1].isLayoutMarginsRelativeArrangement)
            #endif
        }
    }

    @MainActor func testNamedButtonActivatesOnlyWhileEnabled() {
        var taps = 0
        let button = BrandButton("Save") { taps += 1 }
        #if os(macOS)
        XCTAssertEqual(button.accessibilityRole(), .button)
        XCTAssertEqual(button.accessibilityLabel(), "Save")
        #else
        XCTAssertTrue(button.accessibilityTraits.contains(.button))
        XCTAssertEqual(button.accessibilityLabel, "Save")
        #endif
        XCTAssertEqual(taps, 0)
        button.fire()
        XCTAssertEqual(taps, 1)
        button.isEnabled = false
        button.fire()
        XCTAssertEqual(taps, 1)
    }

    @MainActor func testNativeSliderKeepsItsNameAndValueAtBothEnds() throws {
        let description = """
        {"kind":"Slider","role":"Default","flexible":false,"fill":false,
         "text":"Age","minimum":1,"maximum":12,"value":1,"step":1,"icon":"crystal"}
        """
        let options = try JSONDecoder().decode(ComponentOptions.self, from: Data(description.utf8))
        let slider = BrandSlider(options, 0)
        XCTAssertEqual(slider.current, 1)
        #if os(macOS)
        XCTAssertEqual(slider.accessibilityRole(), .slider)
        XCTAssertEqual(slider.accessibilityLabel(), "Age")
        slider.doubleValue = 13
        slider.changed()
        XCTAssertEqual(slider.current, 12)
        slider.doubleValue = 0
        slider.changed()
        #else
        XCTAssertTrue(slider.accessibilityTraits.contains(.adjustable))
        XCTAssertEqual(slider.accessibilityLabel, "Age")
        slider.value = 12
        slider.accessibilityIncrement()
        XCTAssertEqual(slider.current, 12)
        slider.value = 1
        slider.accessibilityDecrement()
        #endif
        XCTAssertEqual(slider.current, 1)
    }
}
