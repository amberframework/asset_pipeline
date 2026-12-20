import XCTest

final class CascadeDashboardTests: XCTestCase {
    func testDiscoverCards() {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", "demo-dashboard"]
        app.launch()
        let host = app.otherElements["cascade-root-host"]
        XCTAssertTrue(host.waitForExistence(timeout: 10))
        let heading = app.staticTexts["Discover heading"]
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(heading.exists)
        XCTAssertTrue(tabs.exists)
        print(app.debugDescription)
        print("DashboardProbe host \(host.frame) heading \(heading.frame) bar \(tabs.frame)")
        let viewport = host.frame
        XCTAssertTrue(viewport.contains(heading.frame))

        // The compatibility tab bar reports window coordinates. Its buttons
        // and the cards both report screen coordinates.
        var tabTop = viewport.maxY
        for title in ["Discover", "Library", "Profile"] {
            let button = tabs.buttons[title]
            XCTAssertTrue(button.exists, title)
            let frame = button.frame
            XCTAssertFalse(frame.isEmpty, title)
            XCTAssertTrue(viewport.contains(frame), title)
            tabTop = min(tabTop, frame.minY)
        }

        var frames: [CGRect] = []
        for (title, subtitle) in [("Nature", "Mountain trails"), ("Coffee", "Local roasters"),
                                  ("Reading", "Recent picks"), ("Music", "New releases")] {
            let card = app.otherElements["demo-dashboard-card-\(title.lowercased())"]
            let name = app.staticTexts[title]
            let detail = app.staticTexts[subtitle]
            XCTAssertTrue(card.exists, title)
            XCTAssertTrue(name.exists, title)
            XCTAssertTrue(detail.exists, subtitle)
            print("DashboardProbe \(title) \(card.frame) title \(name.frame) subtitle \(detail.frame)")
            let box = card.frame
            XCTAssertFalse(box.isEmpty, title)
            XCTAssertTrue(viewport.contains(box), "\(title) \(box) outside \(viewport)")
            XCTAssertGreaterThan(box.minY, heading.frame.maxY, title)
            XCTAssertLessThan(box.maxY, tabTop, title)
            for label in [name, detail] {
                let text = label.frame
                XCTAssertFalse(text.isEmpty, label.label)
                XCTAssertTrue(box.contains(text), "\(label.label) \(text) outside \(box)")
            }
            XCTAssertLessThan(name.frame.maxY, detail.frame.minY, title)
            frames.append(box)
        }
        XCTAssertLessThan(frames[0].maxX, frames[1].minX)
        XCTAssertLessThan(frames[2].maxX, frames[3].minX)
        XCTAssertLessThan(max(frames[0].maxY, frames[1].maxY), min(frames[2].minY, frames[3].minY))
    }

    func testDashboardTabSelection() {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", "demo-dashboard"]
        app.launch()
        let buttons = app.tabBars.buttons
        XCTAssertTrue(buttons["Discover"].waitForExistence(timeout: 10))
        XCTAssertTrue(buttons["Discover"].isSelected)
        for (tab, text) in [("Library", "Notes 2026"), ("Profile", "Jordan Rivera"),
                            ("Discover", "Mountain trails")] {
            let button = buttons[tab]
            XCTAssertTrue(button.exists, tab)
            XCTAssertFalse(button.isSelected, tab)
            XCTAssertTrue(button.isEnabled, tab)
            XCTAssertTrue(button.isHittable, tab)
            print("DashboardProbe tap \(tab) \(button.frame)")
            button.tap()
            XCTAssertTrue(button.wait(for: \.isSelected, toEqual: true, timeout: 5), tab)
            XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5), text)
            print("DashboardProbe selected \(tab) \(button.isSelected) \(text) \(app.staticTexts[text].frame)")
        }
    }
}
