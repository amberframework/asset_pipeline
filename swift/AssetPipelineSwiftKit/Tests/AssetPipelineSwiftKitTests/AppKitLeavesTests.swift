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
        let height = field.frame.height
        state.apskSetText(String(repeating: "Other words that wrap in the same narrow column. ", count: 4))
        column.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(field.alignmentRect(forFrame: field.frame).width, 200.5)
        XCTAssertEqual(field.frame.height, height, accuracy: 0.5)
    }

    /// A paragraph in a leading stack under a window's content view, or in a
    /// card (that stack inside a centered root stack), at a required width.
    private func paragraphInWindow(width: CGFloat, nested: Bool) throws -> (NSView, NSLayoutConstraint, NSTextField, NSWindow) {
        let text = String(repeating: "A paragraph that wraps when its column is narrow. ", count: 4)
        let (field, _) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
        let inner = NSStackView(views: [field])
        inner.orientation = .vertical
        inner.alignment = .leading
        var top: NSView = inner
        if nested {
            let root = NSStackView(views: [inner])
            root.orientation = .vertical
            root.alignment = .centerX
            top = root
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = try XCTUnwrap(window.contentView)
        content.addSubview(top)
        top.translatesAutoresizingMaskIntoConstraints = false
        let windowWidth = content.widthAnchor.constraint(equalToConstant: width)
        NSLayoutConstraint.activate([
            windowWidth,
            top.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            top.topAnchor.constraint(equalTo: content.topAnchor),
        ])
        content.layoutSubtreeIfNeeded()
        content.layoutSubtreeIfNeeded()
        return (content, windowWidth, field, window)
    }

    func testAWrappedParagraphReflowsAtEveryWindowWidth() throws {
        for nested in [false, true] {
            for widths: [CGFloat] in [[200, 600], [300, 500], [400, 300, 600], [600, 300, 500]] {
                let (content, windowWidth, field, window) = try paragraphInWindow(width: widths[0], nested: nested)
                for width in widths.dropFirst() {
                    let before = field.frame.height
                    windowWidth.constant = width
                    content.layoutSubtreeIfNeeded()
                    content.layoutSubtreeIfNeeded()
                    let label = "\(nested ? "card" : "flat") \(widths) at \(width)"
                    XCTAssertEqual(field.alignmentRect(forFrame: field.frame).width, width, accuracy: 1, label)
                    if width > widths[widths.firstIndex(of: width)! - 1] {
                        XCTAssertLessThan(field.frame.height, before, label)
                    } else {
                        XCTAssertGreaterThan(field.frame.height, before, label)
                    }
                }
                window.close()
            }
        }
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

    func testACappedLabelIsAsTallAsAppKitsOwnAtEverySize() {
        let text = String(repeating: "A paragraph that wraps when its column is narrow. ", count: 6)
        for size in [11.0, 13.0, 15.0, 20.0] {
            for cap in [2, 3] {
                let overrides = LabelOverrides()
                overrides.fontSize = NSNumber(value: size)
                overrides.numberOfLines = NSNumber(value: cap)
                let (field, _) = APSKAppKitLabel.make(text: text, overrides: overrides)
                let reference = NSTextField(wrappingLabelWithString: text)
                reference.font = field.font
                reference.maximumNumberOfLines = cap
                for view in [field, reference] {
                    view.translatesAutoresizingMaskIntoConstraints = false
                }
                let column = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 600))
                let stack = NSStackView(views: [field, reference])
                stack.orientation = .vertical
                stack.alignment = .leading
                stack.translatesAutoresizingMaskIntoConstraints = false
                column.addSubview(stack)
                NSLayoutConstraint.activate([
                    column.widthAnchor.constraint(equalToConstant: 200),
                    stack.leadingAnchor.constraint(equalTo: column.leadingAnchor),
                    stack.trailingAnchor.constraint(equalTo: column.trailingAnchor),
                    stack.topAnchor.constraint(equalTo: column.topAnchor),
                ])
                column.layoutSubtreeIfNeeded()
                column.layoutSubtreeIfNeeded()
                XCTAssertEqual(field.frame.height, reference.frame.height, accuracy: 0.5, "\(size) pt, \(cap) lines")
            }
        }
    }

    func testAWrappingLabelIsAsWideAsAOneLineLabel() {
        let (wrapping, _) = APSKAppKitLabel.make(text: "Row 14 · item 99", overrides: LabelOverrides())
        let oneLine = LabelOverrides()
        oneLine.numberOfLines = 1
        let (single, _) = APSKAppKitLabel.make(text: "Row 14 · item 99", overrides: oneLine)
        XCTAssertEqual(wrapping.intrinsicContentSize.width, single.intrinsicContentSize.width, accuracy: 0.5)
    }

    func testARowsControlsKeepTheirWidthWhileItsLabelWraps() {
        let text = "A row label long enough to wrap beside its controls"
        let (field, _) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
        let button = NSButton(title: "Edit 14", target: nil, action: nil)
        let toggle = NSSwitch()
        let row = NSStackView(views: [field, button, toggle])
        row.orientation = .horizontal
        row.alignment = .centerY
        let column = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 200))
        column.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            column.widthAnchor.constraint(equalToConstant: 220),
            row.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            row.topAnchor.constraint(equalTo: column.topAnchor),
        ])
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        XCTAssertFalse(row.hasAmbiguousLayout)
        XCTAssertEqual(button.frame.width, button.intrinsicContentSize.width, accuracy: 0.5)
        XCTAssertEqual(toggle.frame.width, toggle.intrinsicContentSize.width, accuracy: 0.5)
        XCTAssertGreaterThan(field.frame.height, 20)
    }

    private func row(of fields: [NSView], width: CGFloat) -> NSStackView {
        let row = NSStackView(views: fields)
        row.orientation = .horizontal
        row.alignment = .top
        let column = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 300))
        column.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            column.widthAnchor.constraint(equalToConstant: width),
            row.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            row.topAnchor.constraint(equalTo: column.topAnchor),
        ])
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        return row
    }

    func testTwoLongLabelsSplitTheRowEvenly() {
        let text = "A long label with enough words to wrap across several lines in a narrow row"
        for width: CGFloat in [400, 600] {
            let (first, _) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
            let (second, _) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
            let row = row(of: [first, second], width: width)
            XCTAssertFalse(row.hasAmbiguousLayout, "\(width)")
            XCTAssertGreaterThanOrEqual(first.frame.width, width * 0.4, "\(width)")
            XCTAssertGreaterThanOrEqual(second.frame.width, width * 0.4, "\(width)")
            XCTAssertLessThanOrEqual(first.frame.maxX, second.frame.minX)
        }
    }

    func testAShortLabelBesideALongOneKeepsItsTextWidth() {
        let (short, _) = APSKAppKitLabel.make(text: "On", overrides: LabelOverrides())
        let (long, _) = APSKAppKitLabel.make(text: String(repeating: "A long label that wraps beside a short one. ", count: 3), overrides: LabelOverrides())
        let row = row(of: [long, short], width: 400)
        XCTAssertFalse(row.hasAmbiguousLayout)
        XCTAssertEqual(short.alignmentRect(forFrame: short.frame).width, short.intrinsicContentSize.width, accuracy: 0.5)
    }

    func testAOneLineLabelAndAWrappingLabelSplitTheRowInEitherOrder() {
        let oneLine = LabelOverrides()
        oneLine.numberOfLines = 1
        for wrappingFirst in [false, true] {
            let (single, _) = APSKAppKitLabel.make(text: "First: a one-line label that is far too long for its half of the row", overrides: oneLine)
            let (wrapping, _) = APSKAppKitLabel.make(text: "Second: a wrapping label with words that wrap down its half of the row column.", overrides: LabelOverrides())
            let row = row(of: wrappingFirst ? [wrapping, single] : [single, wrapping], width: 400)
            XCTAssertFalse(row.hasAmbiguousLayout, "wrapping first: \(wrappingFirst)")
            XCTAssertGreaterThanOrEqual(wrapping.frame.width, 160, "wrapping first: \(wrappingFirst)")
            XCTAssertGreaterThanOrEqual(single.frame.width, 120, "wrapping first: \(wrappingFirst)")
            XCTAssertLessThan(single.frame.width, single.intrinsicContentSize.width, "truncated, wrapping first: \(wrappingFirst)")
        }
    }

    func testAOneLineLabelsNewTextResharesTheRow() {
        let oneLine = LabelOverrides()
        oneLine.numberOfLines = 1
        let long = "A one-line status that is far too long for its half of the row"
        for wrappingFirst in [false, true] {
            let (single, singleState) = APSKAppKitLabel.make(text: "Hi", overrides: oneLine)
            let (wrapping, _) = APSKAppKitLabel.make(text: "A wrapping label with words that wrap down its half of the row column.", overrides: LabelOverrides())
            let row = row(of: wrappingFirst ? [wrapping, single] : [single, wrapping], width: 400)
            // Short to long: the one-line label takes its share and truncates.
            singleState.apskSetText(long)
            row.superview?.layoutSubtreeIfNeeded()
            XCTAssertFalse(row.hasAmbiguousLayout, "wrapping first: \(wrappingFirst)")
            XCTAssertGreaterThanOrEqual(single.frame.width, 120, "short to long, wrapping first: \(wrappingFirst)")
            XCTAssertLessThan(single.frame.width, single.intrinsicContentSize.width, "truncated, wrapping first: \(wrappingFirst)")
            // Long to short: the wrapping label gets the room back.
            singleState.apskSetText("Hi")
            row.superview?.layoutSubtreeIfNeeded()
            XCTAssertFalse(row.hasAmbiguousLayout, "wrapping first: \(wrappingFirst)")
            XCTAssertEqual(single.alignmentRect(forFrame: single.frame).width, single.intrinsicContentSize.width, accuracy: 0.5, "long to short, wrapping first: \(wrappingFirst)")
            XCTAssertGreaterThan(wrapping.frame.width, 300, "long to short, wrapping first: \(wrappingFirst)")
        }
    }

    func testAOneLineLabelLeavingItsRowDropsItsShare() {
        let oneLine = LabelOverrides()
        oneLine.numberOfLines = 1
        let (single, singleState) = APSKAppKitLabel.make(text: "A one-line status that is far too long for its half of the row", overrides: oneLine)
        let (wrapping, _) = APSKAppKitLabel.make(text: "A wrapping label with words that wrap down its half of the row column.", overrides: LabelOverrides())
        let row = row(of: [single, wrapping], width: 400)
        XCTAssertGreaterThanOrEqual(single.frame.width, 120)
        // Out of the row, it is as wide as its text.
        singleState.apskSetText("Hi")
        row.removeArrangedSubview(single)
        single.removeFromSuperview()
        let column = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        column.addSubview(single)
        NSLayoutConstraint.activate([single.leadingAnchor.constraint(equalTo: column.leadingAnchor), single.topAnchor.constraint(equalTo: column.topAnchor)])
        column.layoutSubtreeIfNeeded()
        XCTAssertEqual(single.alignmentRect(forFrame: single.frame).width, single.intrinsicContentSize.width, accuracy: 0.5)
        // The row it left gives the wrapping label its whole width.
        row.superview?.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(wrapping.frame.width, 380)
    }

    func testNewTextIsMeasuredOnceInTheNextLayoutNotWhenSet() throws {
        let (field, state) = APSKAppKitLabel.make(text: "Row 1 · item 7", overrides: LabelOverrides())
        let wrapping = try XCTUnwrap(field as? APSKWrappingLabelField)
        let row = row(of: [wrapping, NSButton(title: "Tap", target: nil, action: nil)], width: 400)
        let before = wrapping.textMeasurements
        // Setting text only marks the label, however often it changes before
        // the next layout: applying a change does no typesetting.
        state.apskSetText("Row 1 · item 14")
        state.apskSetText("Row 1 · item 21")
        state.apskSetText("Row 1 · item 28, with more words than before")
        XCTAssertEqual(wrapping.textMeasurements, before, "setting text typeset it")
        row.superview?.layoutSubtreeIfNeeded()
        XCTAssertEqual(wrapping.textMeasurements, before + 1, "the next layout typesets the newest text once")
        let probe = NSTextField(labelWithString: "Row 1 · item 28, with more words than before")
        probe.font = wrapping.font
        XCTAssertEqual(wrapping.intrinsicContentSize.width, probe.intrinsicContentSize.width, accuracy: 1)
    }

    func testALabelOutsideAWindowAnswersForNewTextAndFont() throws {
        let (field, state) = APSKAppKitLabel.make(text: "Hi", overrides: LabelOverrides())
        let wrapping = try XCTUnwrap(field as? APSKWrappingLabelField)
        _ = wrapping.intrinsicContentSize
        let long = "A much longer label text than before"
        state.apskSetText(long)
        let probe = NSTextField(labelWithString: long)
        probe.font = wrapping.font
        XCTAssertEqual(wrapping.intrinsicContentSize.width, probe.intrinsicContentSize.width, accuracy: 1, "new text")
        let large = NSFont.systemFont(ofSize: 24)
        wrapping.font = large
        probe.font = large
        XCTAssertEqual(wrapping.intrinsicContentSize.width, probe.intrinsicContentSize.width, accuracy: 1, "new font")
        // Text set through the cell is measured afresh too.
        wrapping.cell?.stringValue = "Hi"
        probe.stringValue = "Hi"
        XCTAssertEqual(wrapping.intrinsicContentSize.width, probe.intrinsicContentSize.width, accuracy: 1, "text set on the cell")
    }

    func testASizeReadBeforeTheNextLayoutIsOneLineAsAppKitsIs() throws {
        let short = "Row 1 · item 7"
        let long = String(repeating: "A long paragraph that wraps in its row. ", count: 6)
        for (from, to) in [(short, long), (long, short)] {
            let (field, state) = APSKAppKitLabel.make(text: from, overrides: LabelOverrides())
            let row = row(of: [field, NSButton(title: "Tap", target: nil, action: nil), NSSwitch()], width: 400)
            state.apskSetText(to)
            let probe = NSTextField(labelWithString: to)
            probe.font = field.font
            XCTAssertEqual(field.intrinsicContentSize.height, probe.intrinsicContentSize.height, accuracy: 1, "read early, \(from.prefix(6)) to \(to.prefix(6))")
            row.superview?.layoutSubtreeIfNeeded()
            row.superview?.layoutSubtreeIfNeeded()
            if to == long { XCTAssertGreaterThan(field.frame.height, 20, "wraps once laid out") }
        }
    }

    func testAFontChangeResizesTheLabelInItsRow() throws {
        let (field, _) = APSKAppKitLabel.make(text: "Row 1 · item 7", overrides: LabelOverrides())
        let changed = row(of: [field, NSButton(title: "Tap", target: nil, action: nil)], width: 400)
        let before = field.frame.width
        field.font = NSFont.systemFont(ofSize: 22)
        changed.superview?.layoutSubtreeIfNeeded()
        changed.superview?.layoutSubtreeIfNeeded()
        let large = LabelOverrides()
        large.fontSize = 22
        let (fresh, _) = APSKAppKitLabel.make(text: "Row 1 · item 7", overrides: large)
        let freshRow = row(of: [fresh, NSButton(title: "Tap", target: nil, action: nil)], width: 400)
        XCTAssertGreaterThan(field.frame.width, before + 10)
        XCTAssertEqual(field.frame.width, fresh.frame.width, accuracy: 1, "as wide as a label made at 22 pt")
        XCTAssertEqual(field.frame.height, fresh.frame.height, accuracy: 1)
        _ = freshRow
    }

    func testControlsKeepTheirWidthBesideUnbreakableText() {
        for text in ["https://example.com/a/very/long/path/that/has/no/spaces/at/all", "これは空白のない長い日本語のラベルで折り返す必要があります"] {
            let (field, _) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
            let button = NSButton(title: "Delete", target: nil, action: nil)
            let toggle = NSSwitch()
            let row = row(of: [field, button, toggle], width: 260)
            XCTAssertFalse(row.hasAmbiguousLayout)
            XCTAssertEqual(button.frame.width, button.intrinsicContentSize.width, accuracy: 0.5, text)
            XCTAssertEqual(toggle.frame.width, toggle.intrinsicContentSize.width, accuracy: 0.5, text)
            XCTAssertGreaterThan(field.frame.height, 20, text)
        }
    }

    func testAOneLineLabelBesideAWrappingLabelLeavesItAWord() {
        let oneLine = LabelOverrides()
        oneLine.numberOfLines = 1
        let (single, _) = APSKAppKitLabel.make(text: String(repeating: "A one-line label that is far too long. ", count: 3), overrides: oneLine)
        let (wrapping, state) = APSKAppKitLabel.make(text: "Wrapping words beside it", overrides: LabelOverrides())
        let row = row(of: [single, wrapping], width: 400)
        XCTAssertFalse(row.hasAmbiguousLayout)
        let word = NSTextFieldCell(textCell: "Wrapping")
        word.font = wrapping.font
        XCTAssertGreaterThanOrEqual(wrapping.frame.width + 0.5, word.cellSize.width)
        // The minimum follows new text.
        state.apskSetText("Extraordinarily")
        row.superview?.layoutSubtreeIfNeeded()
        word.stringValue = "Extraordinarily"
        XCTAssertGreaterThanOrEqual(wrapping.frame.width + 0.5, word.cellSize.width)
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
