import XCTest

/// The rows of buttons on Detail and Settings: every label on one line, equal
/// heights, 12 points apart, starting at the left edge of the column.
final class CascadeButtonRowTests: XCTestCase {
    func testDetailRow() {
        checkRow("demo-detail", [("demo-detail-start", "Start route"), ("demo-detail-save", "Save"),
                                 ("demo-detail-share", "Share")])
    }

    func testSettingsRow() {
        checkRow("demo-settings", [("demo-settings-save", "Save changes"), ("demo-settings-cancel", "Cancel")])
    }

    private func checkRow(_ slug: String, _ buttons: [(id: String, title: String)]) {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", slug]
        app.launch()
        XCTAssertTrue(app.buttons[buttons[0].id].waitForExistence(timeout: 20), slug)
        let window = app.windows.firstMatch.frame
        let frames = buttons.map { app.buttons[$0.id].frame }

        XCTAssertEqual(frames[0].minX, window.minX + 24, accuracy: 1, "left edge of the column")
        XCTAssertLessThanOrEqual(frames[frames.count - 1].maxX, window.maxX - 24, "right edge of the column")
        for (button, frame) in zip(buttons, frames) {
            XCTAssertEqual(frame.height, 44, accuracy: 0.5, "height of \(button.title)")
            XCTAssertEqual(frame.midY, frames[0].midY, accuracy: 0.5, "row of \(button.title)")
            // The label on one line and the 12 points iOS puts on either side.
            let label = (button.title as NSString).size(withAttributes: [.font: UIFont.preferredFont(forTextStyle: .body)])
            XCTAssertEqual(frame.width, label.width + 24, accuracy: 2, "width of \(button.title)")
        }
        for (left, right) in zip(frames, frames.dropFirst()) {
            XCTAssertEqual(right.minX - left.maxX, 12, accuracy: 0.5, "space between buttons, in order")
        }
    }
}
