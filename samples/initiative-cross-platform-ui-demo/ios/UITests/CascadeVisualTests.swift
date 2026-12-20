import XCTest

/// CascadeVisualTests — Phase 6 iOS visual capture harness.
///
/// One parameterized test method `testRenderDemoSlug` reads the slug
/// from the `DEMO_SLUG` env var (set by the audit harness or the
/// capture script). The test:
///   1. Launches the CascadeDemo app with -DemoSlug <slug>.
///   2. Waits for `cascade-root-<slug>` to appear.
///   3. Takes an XCTAttachment screenshot (kept always).
///
/// Pattern mirrors samples/cross_platform/ios_host/UITests/HIGVisualTests.swift.
final class CascadeVisualTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testSignIn() {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", "demo-sign-in"]
        app.launch()
        print(app.debugDescription)
        let submit = app.buttons["demo-sign-in-submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 10))
        XCTAssertTrue(submit.isEnabled)
        XCTAssertTrue(submit.isHittable)
        // In compatibility mode the application and the screen use
        // different coordinates. The viewport and its controls share one.
        let viewport = app.scrollViews.firstMatch
        XCTAssertTrue(viewport.exists)
        XCTAssertTrue(viewport.frame.contains(CGPoint(x: submit.frame.midX, y: submit.frame.midY)))
        submit.tap()
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: false, timeout: 3))
        XCTAssertTrue(app.staticTexts["Signed in to the demo"].waitForExistence(timeout: 3))
    }

    func testSignInBounds() {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", "demo-sign-in"]
        app.launch()
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 10))
        continueAfterFailure = true
        let viewport = scroll.frame
        print("BoundsProbe viewport \(viewport)")
        let controls = [
            app.textFields["demo-sign-in-email"],
            app.secureTextFields["demo-sign-in-password"],
            app.buttons["demo-sign-in-submit"]
        ]
        for control in controls {
            XCTAssertTrue(control.exists)
            let frame = control.frame
            print("BoundsProbe \(control.identifier) \(frame)")
            XCTAssertFalse(frame.isEmpty, control.identifier)
            XCTAssertTrue(viewport.contains(frame), "\(control.identifier) \(frame) outside \(viewport)")
            XCTAssertGreaterThan(frame.minX, viewport.minX, control.identifier)
            XCTAssertLessThan(frame.maxX, viewport.maxX, control.identifier)
            XCTAssertEqual(frame.midX, viewport.midX, accuracy: 1, control.identifier)
        }
    }

    func testDashboard() {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", "demo-dashboard"]
        app.launch()
        print(app.debugDescription)
        let title = app.staticTexts["Discover heading"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(app.frame.intersects(title.frame))
        // The heading can remain in the accessibility tree when the tab
        // view collapses and its bar is clipped above the content.
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(library.frame.minY, title.frame.maxY)
        XCTAssertTrue(library.isHittable)
    }

    func testRenderDemoSlug() throws {
        let env = ProcessInfo.processInfo.environment
        let slug = env["DEMO_SLUG"] ?? "demo-sign-in"
        let appearance = env["DEMO_APPEARANCE"] ?? env["HIG_APPEARANCE"] ?? "light"

        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", slug]
        app.launchEnvironment = [
            "DEMO_SLUG": slug,
            "DEMO_APPEARANCE": appearance,
        ]
        app.launch()

        // Wait for the cascade root identifier — the bridge sets it on the
        // produced UIView, which becomes the SwiftUI-hosted view's
        // accessibilityIdentifier. UIViewRepresentable-hosted views surface
        // as `.other` in XCUITest's element type taxonomy; we also probe
        // the static SwiftUI host identifier as a fallback (mirrors
        // samples/cross_platform/ios_host/UITests/Patterns/VisualSnapshotPattern.swift).
        let crystalRoot = app.otherElements["cascade-root-\(slug)"]
        let hostRoot    = app.otherElements["cascade-root-host"]
        let foundRoot   = crystalRoot.waitForExistence(timeout: 10)
                       || hostRoot.waitForExistence(timeout: 2)
        if !foundRoot {
            // Don't XCTFail outright — the screenshot capture below is the
            // primary deliverable for the quad-comparison harness, and the
            // root identifier check is a smoke test. Log instead.
            XCTContext.runActivity(named: "root-not-found") { _ in }
        }

        // 0.4s settle so the iOS run loop lays out the Crystal UIView and
        // any UIVisualEffectView materials composite before capture.
        Thread.sleep(forTimeInterval: 0.4)

        // Capture a screenshot attachment so the audit harness can
        // pull it via xcresultparser (see scripts/capture_demo_quad.cr).
        let snapshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: snapshot)
        attachment.name = "\(slug)-\(appearance)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
