// MarqueeCopyTests — one copy of a `UI::Marquee`'s items on macOS
// (AppKitLeaves/AppKitMarqueeCopy.swift): the items keep their order in
// right-to-left text, sit `gap` apart, and the copy draws its whole bounds.

#if os(macOS)
import AppKit
import CoreText
import XCTest
@testable import AssetPipelineSwiftKit

final class MarqueeCopyTests: XCTestCase {
    private let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)

    /// Where each item starts on the drawn line, in points from the left.
    private func itemStarts(_ text: NSAttributedString, items: [String]) -> [CGFloat] {
        let line = CTLineCreateWithAttributedString(text)
        var starts: [CGFloat] = []
        var offset = 0
        for item in items {
            // Past the First Strong Isolate that opens the item.
            let first = offset + 1
            starts.append(CTLineGetOffsetForStringIndex(line, first, nil))
            offset = first + (item as NSString).length + 1 + 1
        }
        return starts
    }

    func testRightToLeftItemsKeepTheirOrderInALeftToRightStrip() {
        let items = ["אלף", "בית"]
        let text = APSKMarqueeCopyText.make(items: items, gap: 32, font: font, color: .labelColor, direction: .leftToRight)
        let starts = itemStarts(text, items: items)
        // Isolated, each Hebrew item is its own run: the first item sits on
        // the left, as separate labels in a left-to-right stack would.
        let width = text.size().width
        XCTAssertLessThan(starts[0], width / 2)
        XCTAssertGreaterThan(starts[1], width / 2)
    }

    func testItemsRunFromTheRightInARightToLeftStrip() {
        let items = ["אלף", "בית"]
        let text = APSKMarqueeCopyText.make(items: items, gap: 32, font: font, color: .labelColor, direction: .rightToLeft)
        let starts = itemStarts(text, items: items)
        let width = text.size().width
        // The first item sits on the right, as in a right-to-left stack.
        XCTAssertGreaterThan(starts[0], width / 2)
        XCTAssertLessThan(starts[1], width / 2)
    }

    func testItemsSitGapApartAsSeparateLabelsWould() {
        let items = ["Nimbus", "Hexlab", "Quartz"]
        let text = APSKMarqueeCopyText.make(items: items, gap: 32, font: font, color: .labelColor, direction: .leftToRight)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let separate = items.map { NSAttributedString(string: $0, attributes: attributes).size().width.rounded(.up) }
            .reduce(0, +) + 32 * CGFloat(items.count - 1)
        XCTAssertEqual(text.size().width, separate, accuracy: 1)
    }

    func testTheSecondCopyIsHiddenFromAssistiveTechnology() {
        let first = APSKMarqueeCopyView.make(items: ["Nimbus", "Hexlab"], gap: 32, isFirstCopy: true)
        let second = APSKMarqueeCopyView.make(items: ["Nimbus", "Hexlab"], gap: 32, isFirstCopy: false)
        XCTAssertTrue(first.isAccessibilityElement())
        XCTAssertFalse(second.isAccessibilityElement())
        XCTAssertEqual(first.accessibilityRole(), .staticText)
    }

    func testACopyOutsideAClippingWindowStillDrawsItsWholeBounds() throws {
        let window = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 28))
        window.clipsToBounds = true
        let copy = APSKMarqueeCopyView.make(items: ["Nimbus", "Hexlab", "Quartz"], gap: 32, isFirstCopy: false)
        window.addSubview(copy)
        // Wholly to the right of the window, where the slide brings it in from.
        copy.setFrameOrigin(NSPoint(x: 200, y: 6))
        copy.setFrameSize(copy.intrinsicContentSize)
        let layer = try XCTUnwrap(copy.layer)
        let contents = try XCTUnwrap(layer.contents)
        let image = contents as! CGImage
        XCTAssertEqual(CGFloat(image.width), (copy.bounds.width * layer.contentsScale).rounded(.up))
        // Ink reaches the last item's end: the trailing tenth holds text.
        let data = try XCTUnwrap(image.dataProvider?.data) as Data
        let bytesPerRow = image.bytesPerRow
        let trailingStart = image.width * 9 / 10
        var inkInTrailingTenth = 0
        for row in 0..<image.height {
            for column in trailingStart..<image.width where data[row * bytesPerRow + column * 4 + 3] > 0 {
                inkInTrailingTenth += 1
            }
        }
        XCTAssertGreaterThan(inkInTrailingTenth, 0)
    }
}
#endif
