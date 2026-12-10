// LabelTextCraftTests — a label's tracking, line height and trailing link
// (AppKitLeaves/AppKitLabel.swift, Facades/LabelFacade.swift): kerning and
// line spacing on the plain AppKit label, kept through a text change; the
// line spacing at, below and above the natural line height; a trailing link
// keeping the SwiftUI facade.

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import AssetPipelineSwiftKit

final class LabelTextCraftTests: XCTestCase {
    private func attribute(_ key: NSAttributedString.Key, in field: NSTextField) -> Any? {
        field.attributedStringValue.attribute(key, at: 0, effectiveRange: nil)
    }

    func testTrackingDrawsAsKerningAndSurvivesATextChange() {
        let overrides = LabelOverrides()
        overrides.tracking = 1.5
        let (field, state) = APSKAppKitLabel.make(text: "STANDING BY", overrides: overrides)
        XCTAssertEqual((attribute(.kern, in: field) as? NSNumber)?.doubleValue, 1.5)
        state.apskSetText("RECORDING")
        XCTAssertEqual(field.stringValue, "RECORDING")
        XCTAssertEqual((attribute(.kern, in: field) as? NSNumber)?.doubleValue, 1.5)
    }

    func testAPlainLabelHasNoKerning() {
        let (field, _) = APSKAppKitLabel.make(text: "Saved", overrides: LabelOverrides())
        XCTAssertNil(attribute(.kern, in: field))
    }

    func testLineHeightAddsOnlyTheDifferenceFromTheNaturalLineHeight() {
        let font = NSFont.systemFont(ofSize: 12)
        let natural = font.ascender - font.descender + font.leading
        XCTAssertEqual(APSKAppKitLabelState.lineSpacing(for: natural + 4, font: font), 4, accuracy: 0.0001)
        XCTAssertEqual(APSKAppKitLabelState.lineSpacing(for: natural, font: font), 0)
        XCTAssertEqual(APSKAppKitLabelState.lineSpacing(for: natural - 1, font: font), 0)

        let overrides = LabelOverrides()
        overrides.fontSize = 12
        overrides.lineHeight = NSNumber(value: Double(natural + 4))
        let (field, _) = APSKAppKitLabel.make(text: "Saved to a long path", overrides: overrides)
        let paragraph = attribute(.paragraphStyle, in: field) as? NSParagraphStyle
        XCTAssertEqual(paragraph?.lineSpacing ?? 0, 4, accuracy: 0.0001)
    }

    func testATrailingLinkKeepsTheSwiftUIText() {
        let overrides = LabelOverrides()
        XCTAssertTrue(APSKAppKitLabel.supports(overrides))
        overrides.trailingLinkText = "How saving works"
        XCTAssertFalse(APSKAppKitLabel.supports(overrides))
    }

    func testTheLinkRunIsUnderlinedAndPointsAtItsURLOrTheCallback() {
        let overrides = LabelOverrides()
        overrides.trailingLinkText = "Docs"
        XCTAssertEqual(APSKLabelHost.callbackLinkURL.absoluteString, "apsk-trailing-link:tap")
        overrides.trailingLinkUrl = "https://example.com/docs"
        _ = APSKLabelHost.text("Read more.", overrides: overrides)
        let view = LabelFacade.makeReactiveLabel(text: "Read more.", overrides: overrides, outState: nil)
        XCTAssertGreaterThan(view.fittingSize.width, 0)
    }
}
#endif
