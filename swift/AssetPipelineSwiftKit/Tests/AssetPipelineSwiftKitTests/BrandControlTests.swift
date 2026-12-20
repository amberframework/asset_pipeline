import XCTest
@testable import AssetPipelineSwiftKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

final class BrandControlTests: XCTestCase {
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
