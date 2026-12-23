import XCTest

/// The app uses the whole display instead of a compatibility window.
final class CascadeFitTests: XCTestCase {
    func testWindowFillsTheDisplay() {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", "demo-settings"]
        app.launch()
        XCTAssertTrue(app.otherElements["cascade-root-host"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(app.windows.firstMatch.frame.size, XCUIScreen.main.screenshot().image.size)
    }
}
