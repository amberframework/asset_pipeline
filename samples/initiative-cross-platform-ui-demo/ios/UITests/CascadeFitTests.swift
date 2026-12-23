import XCTest

/// The screens use the whole display, and nothing on them is cut off.
final class CascadeFitTests: XCTestCase {
    private func launch(_ slug: String) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", slug]
        app.launch()
        XCTAssertTrue(app.otherElements["cascade-root-host"].firstMatch.waitForExistence(timeout: 20), slug)
        return app
    }

    func testWindowFillsTheDisplay() {
        let app = launch("demo-settings")
        XCTAssertEqual(app.windows.firstMatch.frame.size, XCUIScreen.main.screenshot().image.size)
    }

    func testEveryControlStaysInsideTheColumn() {
        for (slug, controls) in [
            ("demo-detail", ["demo-detail-start", "demo-detail-save", "demo-detail-share"]),
            ("demo-settings", ["demo-settings-notifications", "demo-settings-appearance",
                               "demo-settings-locale", "demo-settings-volume", "demo-settings-accent-color"]),
            ("demo-tier-three", []),
        ] {
            let app = launch(slug)
            let window = app.windows.firstMatch.frame
            // The column's 24 pt of padding, less 3: SwiftUI draws a switch 2 pt past it.
            let left = window.minX + 21, right = window.maxX - 21
            for id in controls {
                let control = app.descendants(matching: .any)[id].firstMatch
                XCTAssertTrue(control.exists, "\(slug) \(id)")
                XCTAssertGreaterThanOrEqual(control.frame.minX, left, "\(slug) \(id) \(control.frame)")
                XCTAssertLessThanOrEqual(control.frame.maxX, right, "\(slug) \(id) \(control.frame)")
            }
            for kind in [XCUIElement.ElementType.staticText, .button, .slider, .switch, .segmentedControl] {
                for element in app.descendants(matching: kind).allElementsBoundByIndex where !element.frame.isEmpty {
                    let frame = element.frame
                    XCTAssertGreaterThanOrEqual(frame.minX, left, "\(slug) \(element.label) \(frame)")
                    XCTAssertLessThanOrEqual(frame.maxX, right, "\(slug) \(element.label) \(frame)")
                }
            }
            app.terminate()
        }
    }

    func testVolumeSliderCrossesTheColumn() {
        let app = launch("demo-settings")
        let slider = app.sliders.firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.frame.width, app.windows.firstMatch.frame.width - 48, accuracy: 2)
    }
}
