// AppKitLeavesTests — the plain AppKit leaf controls of phase 3 of the
// view-layer plan (Sources/.../AppKitLeaves/): which backing each override
// gets, and that each control looks and behaves as its SwiftUI facade did.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

final class AppKitLeavesTests: XCTestCase {

    // MARK: - Label

    func testPlainLabelIsAnAppKitTextFieldAndTakesNewText() {
        let (field, state) = APSKAppKitLabel.make(text: "Hello", overrides: LabelOverrides())
        XCTAssertEqual(field.stringValue, "Hello")
        state.apskSetText("Goodbye")
        XCTAssertEqual(field.stringValue, "Goodbye")
    }

    func testLabelWithPaddingOrBackgroundKeepsSwiftUI() {
        let padded = LabelOverrides()
        padded.paddingTop = 4
        XCTAssertFalse(APSKAppKitLabel.supports(padded))
        let filled = LabelOverrides()
        filled.backgroundColor = .red
        XCTAssertFalse(APSKAppKitLabel.supports(filled))
        XCTAssertTrue(APSKAppKitLabel.supports(LabelOverrides()))
    }

    func testLabelRolesAndWeightMapToAppKit() {
        let overrides = LabelOverrides()
        overrides.labelRole = "secondary"
        overrides.fontWeight = 3
        overrides.fontSize = 20
        let (field, _) = APSKAppKitLabel.make(text: "Title", overrides: overrides)
        XCTAssertEqual(field.textColor, .secondaryLabelColor)
        XCTAssertEqual(field.font?.pointSize, 20)
    }

    func testStruckThroughLabelKeepsItsAlignmentAndLineBreakAfterNewText() {
        let overrides = LabelOverrides()
        overrides.strikethrough = 1
        overrides.textAlignment = "center"
        overrides.numberOfLines = 1
        let (field, state) = APSKAppKitLabel.make(text: "Milk", overrides: overrides)
        state.apskSetText("Bread")
        let text = field.attributedStringValue
        XCTAssertEqual(text.string, "Bread")
        let paragraph = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(paragraph?.alignment, .center)
        XCTAssertEqual(paragraph?.lineBreakMode, .byTruncatingTail)
        XCTAssertNotNil(text.attribute(.strikethroughStyle, at: 0, effectiveRange: nil))
    }

    func testHiddenLabelKeepsItsSpaceAsSwiftUIDoes() {
        let overrides = LabelOverrides()
        overrides.hidden = 1
        let (field, _) = APSKAppKitLabel.make(text: "Hidden", overrides: overrides)
        XCTAssertFalse(field.isHidden)
        XCTAssertEqual(field.alphaValue, 0)
        XCTAssertFalse(field.isAccessibilityElement())
    }

    func testLongLabelWrapsAndGrowsTallerInANarrowColumn() {
        let text = String(repeating: "A label long enough to wrap in a narrow column. ", count: 4)
        let (field, _) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
        let column = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 400))
        column.addSubview(field)
        column.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            column.widthAnchor.constraint(equalToConstant: 200),
            field.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            field.topAnchor.constraint(equalTo: column.topAnchor),
        ])
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        let oneLine = NSFont.systemFont(ofSize: NSFont.systemFontSize).boundingRectForFont.height
        XCTAssertLessThanOrEqual(field.alignmentRect(forFrame: field.frame).width, 200)
        XCTAssertGreaterThan(field.frame.height, oneLine * 2)
    }

    func testLongerTextTakesTheRoomItsRowHasInsteadOfWrapping() throws {
        let (field, state) = APSKAppKitLabel.make(text: "Row 14 · item 99", overrides: LabelOverrides())
        let row = NSStackView(views: [field])
        row.orientation = .horizontal
        row.alignment = .centerY
        let column = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        column.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: column.trailingAnchor),
            row.topAnchor.constraint(equalTo: column.topAnchor),
        ])
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        let oneLineHeight = field.frame.height
        state.apskSetText("Row 14 · item 100")
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        XCTAssertEqual(field.frame.height, oneLineHeight, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(ceil(field.frame.width), floor(try XCTUnwrap(field.cell).cellSize.width))
        // Shorter text keeps the wrap width: no extra layout pass.
        let wrapWidth = field.preferredMaxLayoutWidth
        state.apskSetText("Row 1")
        XCTAssertEqual(field.preferredMaxLayoutWidth, wrapWidth)
    }

    /// A paragraph in a leading stack that fills a column of the given width
    /// (a required width constraint, as a window's width would be).
    private func paragraphInColumn(width: CGFloat) -> (NSView, NSLayoutConstraint, NSTextField, APSKAppKitLabelState) {
        let text = String(repeating: "A paragraph that wraps when its column is narrow. ", count: 4)
        let (field, state) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
        let stack = NSStackView(views: [field])
        stack.orientation = .vertical
        stack.alignment = .leading
        let column = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 400))
        column.translatesAutoresizingMaskIntoConstraints = false
        column.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let columnWidth = column.widthAnchor.constraint(equalToConstant: width)
        NSLayoutConstraint.activate([
            columnWidth,
            stack.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            stack.topAnchor.constraint(equalTo: column.topAnchor),
        ])
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        return (column, columnWidth, field, state)
    }

    func testAWrappedParagraphReflowsWhenItsColumnWidens() {
        let (column, columnWidth, field, _) = paragraphInColumn(width: 200)
        let narrowHeight = field.frame.height
        XCTAssertLessThanOrEqual(field.alignmentRect(forFrame: field.frame).width, 200.5)
        columnWidth.constant = 600
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(field.frame.width, 400)
        XCTAssertLessThan(field.frame.height, narrowHeight)
    }

    func testAWrappedParagraphKeepsItsWidthThroughNewText() {
        let (column, _, field, state) = paragraphInColumn(width: 200)
        let wrapWidth = field.preferredMaxLayoutWidth
        let height = field.frame.height
        state.apskSetText(String(repeating: "Other words that wrap in the same narrow column. ", count: 4))
        XCTAssertEqual(field.preferredMaxLayoutWidth, wrapWidth)
        column.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(field.alignmentRect(forFrame: field.frame).width, 200.5)
        XCTAssertEqual(field.frame.height, height, accuracy: 0.5)
    }

    func testAWrappedParagraphInANestedStackReflowsWhenTheWindowWidens() throws {
        // A card in the page stack: neither stack stretches its child, so only
        // the window's content view gets wider.
        let text = String(repeating: "A paragraph that wraps when its column is narrow. ", count: 4)
        let (field, _) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
        let inner = NSStackView(views: [field])
        inner.orientation = .vertical
        inner.alignment = .leading
        let root = NSStackView(views: [inner])
        root.orientation = .vertical
        root.alignment = .centerX
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 400), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = try XCTUnwrap(window.contentView)
        content.addSubview(root)
        root.translatesAutoresizingMaskIntoConstraints = false
        let windowWidth = content.widthAnchor.constraint(equalToConstant: 200)
        NSLayoutConstraint.activate([
            windowWidth,
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            root.topAnchor.constraint(equalTo: content.topAnchor),
        ])
        content.layoutSubtreeIfNeeded()
        content.layoutSubtreeIfNeeded()
        let narrowHeight = field.frame.height
        XCTAssertLessThanOrEqual(field.alignmentRect(forFrame: field.frame).width, 200.5)
        windowWidth.constant = 600
        content.layoutSubtreeIfNeeded()
        content.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(field.frame.width, 400)
        XCTAssertLessThan(field.frame.height, narrowHeight)
    }

    func testAStruckThroughLabelAlsoTakesItsRowsRoom() throws {
        let overrides = LabelOverrides()
        overrides.strikethrough = true
        let (field, state) = APSKAppKitLabel.make(text: "Row 14 · item 99", overrides: overrides)
        let column = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        column.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            field.trailingAnchor.constraint(lessThanOrEqualTo: column.trailingAnchor),
            field.topAnchor.constraint(equalTo: column.topAnchor),
        ])
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        let oneLineHeight = field.frame.height
        state.apskSetText("Row 14 · item 100")
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        XCTAssertEqual(field.frame.height, oneLineHeight, accuracy: 0.5)
    }

    func testOnlyAppKitControlsCountAsLeaves() {
        let (field, _) = APSKAppKitLabel.make(text: "Leaf", overrides: LabelOverrides())
        XCTAssertEqual(apskViewIsAppKitLeaf(Unmanaged.passUnretained(field).toOpaque()), 1)
        let padded = LabelOverrides()
        padded.paddingTop = 4
        var state: UnsafeMutableRawPointer? = nil
        let pointer = "Hosted".withCString { apskMakeAppKitLabel($0, Unmanaged.passUnretained(padded).toOpaque(), &state) }
        let hosted = Unmanaged<NSView>.fromOpaque(pointer).takeRetainedValue()
        XCTAssertEqual(apskViewIsAppKitLeaf(Unmanaged.passUnretained(hosted).toOpaque()), 0)
        if let state { Unmanaged<AnyObject>.fromOpaque(state).release() }
    }
}
#endif
