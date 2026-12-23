import XCTest

final class CascadeTabViewTests: XCTestCase {
    /// The dashboard's cards end above the middle of the display and nothing
    /// lies between them and the tab bar, so that part of the screen has the
    /// background's one color.
    func testTheEmptyPartOfATabIsPlain() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoSlug", "demo-dashboard"]
        app.launch()
        let tab = app.tabBars.buttons["Discover"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        let window = app.windows.firstMatch
        let top = window.frame.height * 0.6
        let area = CGRect(x: 0, y: top, width: window.frame.width, height: tab.frame.minY - 40 - top)
        XCTAssertGreaterThan(area.height, 100)

        let picture = try XCTUnwrap(window.screenshot().image.cgImage)
        let scale = CGFloat(picture.width) / window.frame.width
        let part = try XCTUnwrap(picture.cropping(to: area.applying(.init(scaleX: scale, y: scale)).integral))
        var pixels = [UInt8](repeating: 0, count: part.width * part.height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: part.width, height: part.height, bitsPerComponent: 8,
                bytesPerRow: part.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        }
        var spread = 0
        for index in pixels.indices {
            spread = max(spread, abs(Int(pixels[index]) - Int(pixels[index % 4])))
        }
        XCTAssertEqual(spread, 0, "a color lies \(spread) steps from the first pixel's")
    }
}
