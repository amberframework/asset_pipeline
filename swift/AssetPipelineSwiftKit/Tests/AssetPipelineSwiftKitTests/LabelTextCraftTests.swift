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

    func testOneCharacterOfLinkTextIsALinkAndEmptyTextIsNone() {
        let overrides = LabelOverrides()
        overrides.trailingLinkText = "x"
        XCTAssertTrue(APSKLabelHost.hasTrailingLink(overrides))
        XCTAssertFalse(APSKAppKitLabel.supports(overrides))
        overrides.trailingLinkText = ""
        XCTAssertFalse(APSKLabelHost.hasTrailingLink(overrides))
        XCTAssertTrue(APSKAppKitLabel.supports(overrides))
    }

    func testTheLinkPointsAtItsURLAndFallsBackToTheCallbackURL() {
        let overrides = LabelOverrides()
        overrides.trailingLinkText = "Docs"
        XCTAssertEqual(APSKLabelHost.linkURL(overrides), APSKLabelHost.callbackLinkURL)
        overrides.trailingLinkUrl = ""
        XCTAssertEqual(APSKLabelHost.linkURL(overrides), APSKLabelHost.callbackLinkURL)
        overrides.trailingLinkUrl = "not a url"
        XCTAssertEqual(APSKLabelHost.linkURL(overrides), APSKLabelHost.callbackLinkURL)
        XCTAssertEqual(APSKLabelHost.linkClick(url: APSKLabelHost.linkURL(overrides), token: 0), .ignored)
        overrides.trailingLinkUrl = "docs/saving"
        XCTAssertEqual(APSKLabelHost.linkURL(overrides), APSKLabelHost.callbackLinkURL)
        overrides.trailingLinkUrl = "mailto:help@example.com"
        XCTAssertEqual(APSKLabelHost.linkURL(overrides).scheme, "mailto")
        overrides.trailingLinkUrl = "https://example.com/docs"
        XCTAssertEqual(APSKLabelHost.linkURL(overrides).absoluteString, "https://example.com/docs")
    }

    func testAClickCallsBackOpensARealURLAndIgnoresTheCallbackURLWithNoCallback() {
        let real = URL(string: "https://example.com")!
        XCTAssertEqual(APSKLabelHost.linkClick(url: real, token: 7), .callsBack)
        XCTAssertEqual(APSKLabelHost.linkClick(url: APSKLabelHost.callbackLinkURL, token: 1), .callsBack)
        XCTAssertEqual(APSKLabelHost.linkClick(url: real, token: 0), .opensURL)
        XCTAssertEqual(APSKLabelHost.linkClick(url: APSKLabelHost.callbackLinkURL, token: 0), .ignored)
    }

    func testTheFacadeWithALinkMounts() {
        let overrides = LabelOverrides()
        overrides.trailingLinkText = "Docs"
        overrides.trailingLinkUrl = "https://example.com/docs"
        let view = LabelFacade.makeReactiveLabel(text: "Read more.", overrides: overrides, outState: nil)
        XCTAssertGreaterThan(view.fittingSize.width, 0)
    }
}
#endif
