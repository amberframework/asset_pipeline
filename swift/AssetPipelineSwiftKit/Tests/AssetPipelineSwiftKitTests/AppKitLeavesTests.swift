// AppKitLeavesTests — the plain AppKit leaf controls of phase 3 of the
// view-layer plan (Sources/.../AppKitLeaves/): which backing each override
// gets, and that each control looks and behaves as its SwiftUI facade did.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

private func pumpMainRunloop(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
}

private func isHosting(_ view: NSView) -> Bool {
    String(describing: type(of: view)).contains("HostingView")
}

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

    /// The free width a row's controls leave is measured once per main-queue
    /// turn for all the row's wrapping labels: a control's fitting size lays
    /// it out in a layout engine of its own. A new row width measures again.
    func testARowMeasuresItsControlsOnceForAllItsWrappingLabels() throws {
        let (first, _) = APSKAppKitLabel.make(text: "A first wrapping label with words enough to wrap in its share.", overrides: LabelOverrides())
        let (second, _) = APSKAppKitLabel.make(text: "A second wrapping label with words enough to wrap in its share.", overrides: LabelOverrides())
        let control = FittingSizeCountingButton(title: "Tap", target: nil, action: nil)
        let row = row(of: [first, control, second], width: 400)
        XCTAssertEqual(control.fittingSizeReads, 1, "one measurement for both labels")
        XCTAssertFalse(row.hasAmbiguousLayout)
        let share = floor((400 - 2 * row.spacing - control.fittingSize.width) / 2)
        XCTAssertGreaterThanOrEqual(first.frame.width, share - 1)
        XCTAssertGreaterThanOrEqual(second.frame.width, share - 1)
        // The next turn, at a new width, measures once again.
        pumpMainRunloop(0.05)
        control.fittingSizeReads = 0
        let column = try XCTUnwrap(row.superview)
        let columnWidth = try XCTUnwrap(column.constraints.first { $0.firstAttribute == .width && $0.firstItem === column })
        columnWidth.constant = 300
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        XCTAssertEqual(control.fittingSizeReads, 1, "one measurement at the new width")
    }

    /// A control that pins its width (the renderer's 999 pin for a sized
    /// view, such as a 32-wide image) takes that width in the share, with no
    /// fitting-size measurement.
    func testAControlWithAPinnedWidthIsNotMeasured() throws {
        let (label, _) = APSKAppKitLabel.make(text: "A wrapping label with words enough to wrap in its share of the row.", overrides: LabelOverrides())
        let control = FittingSizeCountingButton(title: "Tap", target: nil, action: nil)
        control.translatesAutoresizingMaskIntoConstraints = false
        let pin = control.widthAnchor.constraint(equalToConstant: 32)
        pin.priority = NSLayoutConstraint.Priority(999)
        pin.isActive = true
        let row = row(of: [label, control], width: 300)
        XCTAssertEqual(control.fittingSizeReads, 0, "the pin is the control's width")
        XCTAssertGreaterThan(control.intrinsicContentSize.width, 0, "its content-size constraints are no pin")
        XCTAssertFalse(row.hasAmbiguousLayout)
        XCTAssertEqual(control.frame.width, 32, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(label.frame.width, floor(300 - row.spacing - 32) - 1)
    }

    /// An AppKit button and switch keep the fitting width a row measures
    /// them at: a label's new text on a later turn reads it again without a
    /// layout engine, and each title, font or control-size change measures
    /// once more. The kept width is the fitting size AppKit gives every time.
    func testAButtonAndSwitchKeepTheirFittingWidthUntilTheyChange() throws {
        let (field, labelState) = APSKAppKitLabel.make(text: "Row 1 · item 7, with words enough to wrap beside its controls", overrides: LabelOverrides())
        let (button, buttonState) = APSKAppKitButtonFactory.make(label: "Edit 1", overrides: ButtonOverrides(), actionToken: 0)
        let (toggle, _) = APSKAppKitToggleFactory.make(label: "On", isOn: true, overrides: ToggleOverrides(), actionToken: 0)
        let row = row(of: [field, button, toggle], width: 300)
        let column = try XCTUnwrap(row.superview)
        XCTAssertEqual(button.fittingWidthCache.measurements, 1)
        XCTAssertEqual(toggle.fittingWidthCache.measurements, 1)

        func assertKeptWidthsMatchAppKit(_ step: String) {
            XCTAssertEqual(APSKWrappingLabelField.fittingWidth(of: button), button.fittingSize.width, "button, \(step)")
            XCTAssertEqual(APSKWrappingLabelField.fittingWidth(of: toggle), toggle.fittingSize.width, "switch, \(step)")
        }
        /// The next turn: the label takes new text and the row lays out.
        var item = 7
        func nextTap() {
            pumpMainRunloop(0.02)
            item += 7
            labelState.apskSetText("Row 1 · item \(item), with words enough to wrap beside its controls")
            column.layoutSubtreeIfNeeded()
            column.layoutSubtreeIfNeeded()
        }

        nextTap()
        nextTap()
        XCTAssertEqual(button.fittingWidthCache.measurements, 1, "new label text reads the kept width")
        XCTAssertEqual(toggle.fittingWidthCache.measurements, 1, "new label text reads the kept width")
        assertKeptWidthsMatchAppKit("label text")

        let narrow = APSKWrappingLabelField.fittingWidth(of: button)
        buttonState.apskSetLabel("Edit 1 with a longer title")
        nextTap()
        XCTAssertEqual(button.fittingWidthCache.measurements, 2, "a new title measures once")
        XCTAssertGreaterThan(APSKWrappingLabelField.fittingWidth(of: button), narrow)
        assertKeptWidthsMatchAppKit("title")

        button.button.font = NSFont.systemFont(ofSize: 20)
        nextTap()
        XCTAssertEqual(button.fittingWidthCache.measurements, 3, "a new font measures once")
        assertKeptWidthsMatchAppKit("font")

        button.button.controlSize = .large
        nextTap()
        XCTAssertEqual(button.fittingWidthCache.measurements, 4, "a new control size measures once")
        assertKeptWidthsMatchAppKit("control size")

        // A constraint added to the control is part of its fitting size.
        let minimum = button.widthAnchor.constraint(greaterThanOrEqualToConstant: 260)
        minimum.priority = .required
        minimum.isActive = true
        XCTAssertEqual(APSKWrappingLabelField.fittingWidth(of: button), 260, accuracy: 0.5)
        assertKeptWidthsMatchAppKit("added constraint")
        minimum.isActive = false
        assertKeptWidthsMatchAppKit("removed constraint")

        // The switch measures again when an action's error line shows.
        let before = toggle.fittingWidthCache.measurements
        toggle.look.actionPhase.runsActions = true
        nextTap()
        XCTAssertEqual(toggle.fittingWidthCache.measurements, before + 1, "the spinner slot measures once")
        assertKeptWidthsMatchAppKit("spinner slot")
        XCTAssertTrue(toggle.look.actionPhase.begin())
        toggle.look.actionPhase.finish(.failure, message: "Could not save a long error message")
        pumpMainRunloop(0.8)
        nextTap()
        assertKeptWidthsMatchAppKit("error line")
        XCTAssertFalse(row.hasAmbiguousLayout)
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

    // MARK: - Button

    func testCachedButtonSizeMatchesAppKit() {
        for title in ["Edit 1", "Save draft", "W", "Edit 39", "A much longer button title"] {
            let (view, _) = APSKAppKitButtonFactory.make(label: title, overrides: ButtonOverrides(), actionToken: 0)
            let stock = NSButton(frame: .zero)
            stock.bezelStyle = .push
            stock.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
            stock.title = title
            XCTAssertEqual(view.button.intrinsicContentSize, stock.intrinsicContentSize, "title \(title)")
            XCTAssertEqual(view.intrinsicContentSize, stock.intrinsicContentSize, "title \(title)")
        }
    }

    func testProminentDestructiveOrColoredButtonsKeepSwiftUI() {
        let prominent = ButtonOverrides()
        prominent.style = "prominent"
        XCTAssertFalse(APSKAppKitButtonFactory.supports(prominent))
        let destructive = ButtonOverrides()
        destructive.role = "destructive"
        XCTAssertFalse(APSKAppKitButtonFactory.supports(destructive))
        let colored = ButtonOverrides()
        colored.backgroundColor = .blue
        XCTAssertFalse(APSKAppKitButtonFactory.supports(colored))
        let borderless = ButtonOverrides()
        borderless.style = "borderless"
        XCTAssertTrue(APSKAppKitButtonFactory.supports(borderless))
    }

    func testAnExplicitDefaultStyleKeepsTheAppKitButton() {
        let chosen = ButtonOverrides()
        chosen.style = "default"
        XCTAssertTrue(APSKAppKitButtonFactory.supports(chosen))
        let (view, _) = APSKAppKitButtonFactory.make(label: "Save", overrides: chosen, actionToken: 0)
        XCTAssertTrue(view.button.isBordered)
        XCTAssertEqual(view.button.bezelStyle, .push)
    }

    func testButtonSettersRetitleAndDisable() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save", overrides: ButtonOverrides(), actionToken: 0)
        state.apskSetLabel("Saved")
        XCTAssertEqual(view.button.title, "Saved")
        state.apskSetDisabled(true)
        XCTAssertFalse(view.button.isEnabled)
        state.apskSetDisabled(false)
        XCTAssertTrue(view.button.isEnabled)
    }

    func testBusyCoversTheTitleKeepsTheSizeAndDisables() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save draft", overrides: ButtonOverrides(), actionToken: 0)
        state.actionPhase.runsActions = true
        let size = view.intrinsicContentSize
        XCTAssertTrue(state.actionPhase.begin())
        pumpMainRunloop(0.15)
        XCTAssertEqual(state.actionPhase.phase, .busy)
        XCTAssertEqual(view.button.title, "")
        XCTAssertFalse(view.button.isEnabled)
        XCTAssertEqual(view.intrinsicContentSize, size)
        XCTAssertEqual(view.button.accessibilityLabel(), "Save draft, busy")
    }

    func testErrorBringsTheTitleBackAndShowsTheMessageUnderTheButton() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save draft", overrides: ButtonOverrides(), actionToken: 0)
        let size = view.intrinsicContentSize
        state.actionPhase.runsActions = true
        XCTAssertTrue(state.actionPhase.begin())
        state.actionPhase.finish(.failure, message: "Could not save")
        XCTAssertEqual(view.button.title, "Save draft")
        XCTAssertTrue(view.button.isEnabled)
        XCTAssertFalse(view.look.errorLine.isHidden)
        XCTAssertEqual(view.look.errorLine.text, "Could not save")
        XCTAssertGreaterThan(view.intrinsicContentSize.height, size.height)
    }

    /// A control that runs actions keeps the error line's room from the
    /// start, so the error and the busy look that hides it again never
    /// change its height (the views after it stay where they are).
    func testErrorLineComesAndGoesInsideTheRoomTheButtonKeeps() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save draft", overrides: ButtonOverrides(), actionToken: 0)
        let bare = view.intrinsicContentSize
        state.actionPhase.runsActions = true
        let rest = view.intrinsicContentSize
        XCTAssertGreaterThan(rest.height, bare.height, "the room comes with actions")
        XCTAssertTrue(state.actionPhase.begin())
        XCTAssertEqual(view.intrinsicContentSize.height, rest.height, "pending")
        state.actionPhase.finish(.failure, message: "Could not\nsave")
        XCTAssertFalse(view.look.errorLine.isHidden)
        XCTAssertEqual(view.look.errorLine.text, "Could not save", "one line")
        XCTAssertEqual(view.intrinsicContentSize.height, rest.height, "error")
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(view.look.errorLine.frame.maxY, view.bounds.maxY, "the line fits in the room")
        XCTAssertTrue(state.actionPhase.begin())
        XCTAssertTrue(view.look.errorLine.isHidden, "the next action hides the line")
        XCTAssertEqual(view.intrinsicContentSize.height, rest.height, "the next action")
    }

    /// In a row the button keeps no room, so at rest it stays centered on
    /// the views beside it; it grows only while the line shows.
    func testActionButtonInARowKeepsNoRoomAndStaysCenteredOnItsLabel() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save draft", overrides: ButtonOverrides(), actionToken: 0)
        let label = NSTextField(labelWithString: "Row 1")
        let row = NSStackView(views: [label, view])
        row.orientation = .horizontal
        row.alignment = .centerY
        let bare = view.intrinsicContentSize
        state.actionPhase.runsActions = true
        XCTAssertEqual(view.intrinsicContentSize.height, bare.height, "no room in a row")
        row.frame = NSRect(x: 0, y: 0, width: 300, height: 60)
        row.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.frame.midY, label.frame.midY, accuracy: 1, "centered on its label")
        XCTAssertTrue(state.actionPhase.begin())
        state.actionPhase.finish(.failure, message: "Could not save")
        XCTAssertGreaterThan(view.intrinsicContentSize.height, bare.height, "the line still shows under it")
    }

    /// A button or switch with no action never shows the spinner, check mark,
    /// progress bar or error line, so it mounts none of them; turning actions
    /// on adds them before the first tap.
    func testPhasePartsAreMadeOnlyWhenTheControlRunsActions() {
        let (button, buttonState) = APSKAppKitButtonFactory.make(label: "Edit 1", overrides: ButtonOverrides(), actionToken: 0)
        XCTAssertFalse(button.look.hasParts)
        XCTAssertEqual(button.subviews, [button.button])
        XCTAssertTrue(button.button.subviews.isEmpty)
        button.frame = NSRect(origin: .zero, size: button.intrinsicContentSize)
        button.layoutSubtreeIfNeeded()
        XCTAssertFalse(button.look.hasParts, "layout leaves them unmade")
        buttonState.actionPhase.runsActions = true
        XCTAssertTrue(button.look.hasParts)
        XCTAssertTrue(button.button.subviews.contains(button.look.spinner))
        XCTAssertTrue(button.button.subviews.contains(button.look.checkMark))
        XCTAssertTrue(button.button.subviews.contains(button.look.progressBar))
        XCTAssertTrue(button.subviews.contains(button.look.errorLine))

        let (toggle, toggleState) = APSKAppKitToggleFactory.make(label: "On", isOn: true, overrides: systemSwitchStyle(), actionToken: 0)
        XCTAssertFalse(toggle.look.hasParts)
        let size = toggle.intrinsicContentSize
        toggleState.actionPhase.runsActions = true
        XCTAssertTrue(toggle.look.hasParts)
        XCTAssertTrue(toggle.subviews.contains(toggle.look.spinner))
        XCTAssertTrue(toggle.subviews.contains(toggle.look.errorLine))
        XCTAssertEqual(toggle.intrinsicContentSize.width,
                       size.width + APSKAppKitToggleMetrics.spinnerSpacing + APSKAppKitToggleMetrics.spinnerSlot,
                       "the spinner slot comes with actions, as before")

        // The switch's error mark (track tint and ring) comes with its first error.
        let well = toggle.well
        XCTAssertNotNil(well)
        XCTAssertNil(well?.errorMark)
        XCTAssertEqual(well?.subviews.count, 1)
        well?.showError(true)
        let mark = well?.errorMark
        XCTAssertNotNil(mark)
        XCTAssertEqual(well?.subviews.count, 3)
        if let well, let mark {
            XCTAssertEqual(well.subviews, [mark.trackTint, well.toggle, mark.ring], "tint under the switch, ring over it")
            XCTAssertEqual(mark.trackTint.alphaValue, 1, "outside a window the mark is set at once")
        }
    }

    // MARK: - Toggle

    func testSystemStyleIsAppKitsSwitchAndTakesValues() {
        let (view, state) = APSKAppKitToggleFactory.make(label: "On", isOn: true, overrides: systemSwitchStyle(), actionToken: 0)
        let control = view.control as? NSSwitch
        XCTAssertNotNil(control)
        XCTAssertEqual(control?.state, .on)
        state.apskSetValueProgrammatically(false)
        XCTAssertEqual(control?.state, .off)
    }

    func testDefaultToggleIsTheDrawnSwitchAndTakesValues() {
        let (view, state) = APSKAppKitToggleFactory.make(label: "On", isOn: true, overrides: ToggleOverrides(), actionToken: 0)
        let control = view.control as? APSKDrawnSwitch
        XCTAssertNotNil(control, "a toggle with no style mounts the drawn switch, not NSSwitch")
        XCTAssertEqual(control?.isShownOn, true)
        XCTAssertNotNil(view.switchWell, "the drawn switch has the error well too")
        state.apskSetValueProgrammatically(false)
        XCTAssertEqual(control?.isShownOn, false)
        let switchStyle = ToggleOverrides()
        switchStyle.toggleStyle = "switch"
        XCTAssertTrue(APSKAppKitToggleFactory.make(label: "On", isOn: true, overrides: switchStyle, actionToken: 0).0.control is APSKDrawnSwitch)
    }

    func testCheckboxStyleIsAnAppKitCheckbox() {
        let overrides = ToggleOverrides()
        overrides.toggleStyle = "checkbox"
        let (view, _) = APSKAppKitToggleFactory.make(label: "Remember", isOn: false, overrides: overrides, actionToken: 0)
        XCTAssertFalse(view.control is NSSwitch)
        // The box carries its own title after it (a click on the title
        // flips it), as SwiftUI's checkbox does; no separate label.
        XCTAssertEqual((view.control as? NSButton)?.title, "Remember")
        XCTAssertNil(view.label)
        XCTAssertNil(view.well)
    }

    func testHiddenButtonAndToggleTakeNoClicksOrFocus() {
        let buttonOverrides = ButtonOverrides()
        buttonOverrides.hidden = 1
        let (button, _) = APSKAppKitButtonFactory.make(label: "Delete", overrides: buttonOverrides, actionToken: 0)
        let toggleOverrides = ToggleOverrides()
        toggleOverrides.hidden = 1
        let (toggle, _) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: toggleOverrides, actionToken: 0)
        for (view, control) in [(button as NSView, button.button as NSControl), (toggle as NSView, toggle.control)] {
            view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
            view.layoutSubtreeIfNeeded()
            let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
            XCTAssertNil(view.hitTest(view.convert(center, to: view.superview)), "\(type(of: control)) still takes clicks")
            // Holds with Full Keyboard Access off too, unlike acceptsFirstResponder.
            XCTAssertTrue(control.refusesFirstResponder, "\(type(of: control)) still takes focus")
            XCTAssertFalse(control.isAccessibilityElement())
            XCTAssertEqual(view.alphaValue, 0)
        }
    }

    func testRetitledButtonIsReadByItsNewTitle() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save", overrides: ButtonOverrides(), actionToken: 0)
        state.apskSetLabel("Save 3 items")
        XCTAssertEqual(view.button.accessibilityLabel(), "Save 3 items")
        state.actionPhase.runsActions = true
        _ = state.actionPhase.begin()
        pumpMainRunloop(0.15)
        XCTAssertEqual(view.button.accessibilityLabel(), "Save 3 items, busy")
    }

    func testToggleLabelGetsTheWidthItDraws() throws {
        let (view, _) = APSKAppKitToggleFactory.make(label: "Sync", isOn: true, overrides: systemSwitchStyle(), actionToken: 0)
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        let field = try XCTUnwrap(view.label)
        // The cell draws the text with its padding; the frame must hold it.
        XCTAssertGreaterThanOrEqual(field.frame.width, try XCTUnwrap(field.cell).cellSize.width)
        XCTAssertLessThanOrEqual(field.frame.maxX + APSKAppKitToggleMetrics.labelSpacing - APSKAppKitSwitchWell.markOutset,
                                 try XCTUnwrap(view.well).frame.minX + 0.5)
    }

    func testErrorMessageGetsTheWidthItDraws() throws {
        let line = APSKAppKitErrorLine()
        line.text = "Could not save"
        line.isHidden = false
        line.frame = NSRect(origin: .zero, size: line.intrinsicContentSize)
        line.layoutSubtreeIfNeeded()
        let message = try XCTUnwrap(line.subviews.compactMap { $0 as? NSTextField }.first)
        XCTAssertGreaterThanOrEqual(message.frame.width, try XCTUnwrap(message.cell).cellSize.width)
    }

    func testToggleTitleIsReadOnceThroughTheSwitch() {
        let (view, _) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: ToggleOverrides(), actionToken: 0)
        XCTAssertEqual(view.control.accessibilityLabel(), "Sync")
        XCTAssertEqual(view.label?.isAccessibilityElement(), false)
    }

    func testToggleWithAButtonStyleOrTintKeepsSwiftUI() {
        let button = ToggleOverrides()
        button.toggleStyle = "button"
        XCTAssertFalse(APSKAppKitToggleFactory.supports(button))
        let tinted = ToggleOverrides()
        tinted.foregroundColor = .green
        XCTAssertFalse(APSKAppKitToggleFactory.supports(tinted))
    }

    func testAFlipWhileBusyIsPutBack() {
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: systemSwitchStyle(), actionToken: 0)
        let control = view.control as! NSSwitch
        state.actionPhase.runsActions = true
        control.state = .on
        view.flipped(control)
        XCTAssertEqual(state.actionPhase.phase, .pending)
        control.state = .off
        view.flipped(control)
        XCTAssertEqual(control.state, .on)
    }

    func testMakeEntryPointsFallBackToTheSwiftUIFacade() {
        let overrides = ButtonOverrides()
        overrides.style = "prominent"
        var state: UnsafeMutableRawPointer? = nil
        let pointer = "Go".withCString { apskMakeAppKitButton($0, Unmanaged.passUnretained(overrides).toOpaque(), 0, &state) }
        let view = Unmanaged<NSView>.fromOpaque(pointer).takeRetainedValue()
        XCTAssertTrue(isHosting(view))
        if let state { Unmanaged<AnyObject>.fromOpaque(state).release() }
    }

    // MARK: - Toggle look (Seth's review of the phase 3 captures, 2026-11-29)

    func testOnSwitchMatchesAStockNSSwitchInLightAndDark() throws {
        let capture = try XCTUnwrap(windowServerCapture(), "CGWindowListCreateImage is not available")
        try requireCompositedScreen(capture)
        drawAsTheFrontmostApp(during: self)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let (view, _) = APSKAppKitToggleFactory.make(label: "", isOn: true, overrides: systemSwitchStyle(), actionToken: 0)
            let window = try hostInFrontmostWindow(view, appearance: appearance)
            let stock = NSSwitch(frame: .zero)
            stock.state = .on
            stock.frame = NSRect(origin: NSPoint(x: 140, y: 23), size: stock.intrinsicContentSize)
            window.contentView?.addSubview(stock)
            pumpMainRunloop(0.5)
            let ours = try XCTUnwrap(view.well).toggle
            XCTAssertEqual(ours.frame.size, stock.frame.size)
            let shot = try XCTUnwrap(capture(window))
            saveCapture(shot, named: "on_switch_\(appearance.rawValue)")
            let image = NSBitmapImageRep(cgImage: shot)
            let difference = meanDifference(image, ours.convert(ours.bounds, to: nil), stock.frame, in: window)
            // Whatever the screen draws for an "on" switch, ours draws the
            // same. A test process draws both in the inactive look (macOS
            // 26's switch draws through SwiftUI, which takes the active look
            // only from an app that is frontmost from launch). The accent
            // itself shows in the review captures, made by such an app
            // (phase3-evidence/review-captures/toggle_switch_style_normal_*).
            XCTAssertLessThan(difference, 0.02, "\(appearance.rawValue): our on switch differs from a stock NSSwitch by \(difference)")
            window.orderOut(nil)
        }
    }

    func testTheSwitchFollowsTheEffectsReduceMotionSetting() {
        let (view, _) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: ToggleOverrides(), actionToken: 0)
        defer { APSKEffectEnvironment.reduceMotionOverride = nil }
        APSKEffectEnvironment.reduceMotionOverride = true
        XCTAssertTrue(view.reducesMotion())
        APSKEffectEnvironment.reduceMotionOverride = false
        XCTAssertFalse(view.reducesMotion())
    }

    func testPressedSwitchKeepsItsKnob() throws {
        let capture = try XCTUnwrap(windowServerCapture(), "CGWindowListCreateImage is not available")
        try requireCompositedScreen(capture)
        drawAsTheFrontmostApp(during: self)
        let (view, _) = APSKAppKitToggleFactory.make(label: "", isOn: true, overrides: systemSwitchStyle(), actionToken: 0)
        let ours = try XCTUnwrap(view.well).toggle
        let oursChange = try heldSwitchChange(ours, hostedAs: view, capture: capture, name: "pressed_switch_knob")
        let stock = NSSwitch()
        stock.state = .on
        let stockChange = try heldSwitchChange(stock, hostedAs: stock, capture: capture, name: "pressed_switch_knob_stock")
        // The press reached each switch: letting go flipped it.
        XCTAssertEqual(ours.state, .off, "our switch took the press")
        XCTAssertEqual(stock.state, .off, "the stock switch took the press")
        // Held, a switch draws its held look: on macOS 26 a glass lens over
        // the knob, which only the window server composites, and in a test
        // process the active track too. Holding ours changes its pixels as
        // much as holding a stock switch on the same screen changes the
        // stock one's (the lens's rim is thinner at 1x than at 2x).
        XCTAssertGreaterThan(stockChange, 0.01, "holding the stock switch changes how it draws on this screen")
        XCTAssertGreaterThanOrEqual(oursChange, stockChange * 0.6, "holding our switch shows the held look (active track and lens) as a stock one does (ours \(oursChange), stock \(stockChange))")
    }

    /// Captures *toggle* (inside *view*, hosted in a frontmost window) at
    /// rest, holds the mouse down on it, captures it again while AppKit
    /// tracks the press, lets go, and returns how much the press changed
    /// its pixels (mean per-channel difference over the switch).
    private func heldSwitchChange(_ toggle: NSSwitch, hostedAs view: NSView, capture: @escaping (NSWindow) -> CGImage?, name: String) throws -> CGFloat {
        if view === toggle { toggle.frame.size = toggle.intrinsicContentSize }
        let window = try hostInFrontmostWindow(view, appearance: .aqua)
        defer { window.orderOut(nil) }
        pumpMainRunloop(0.4)
        let frame = toggle.convert(toggle.bounds, to: nil)
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let rest = try XCTUnwrap(capture(window))
        var held: CGImage?
        let release = Timer(timeInterval: 0.35, repeats: false) { _ in
            held = capture(window)
            NSApp.postEvent(mouseEvent(.leftMouseUp, at: center, in: window), atStart: false)
        }
        RunLoop.main.add(release, forMode: .common)
        NSApp.sendEvent(mouseEvent(.leftMouseDown, at: center, in: window))
        dispatchEvents(for: 0.6)
        let image = try XCTUnwrap(held)
        saveCapture(image, named: name)
        return meanChange(NSBitmapImageRep(cgImage: rest), NSBitmapImageRep(cgImage: image), over: frame, in: window)
    }

    func testFailedActionSlidesTheSwitchBack() throws {
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: systemSwitchStyle(), actionToken: 0)
        view.reducesMotion = { false }
        let window = try hostInFrontmostWindow(view, appearance: .aqua)
        let toggle = try XCTUnwrap(view.well).toggle
        state.actionPhase.runsActions = true
        toggle.state = .on
        view.flipped(toggle)
        pumpMainRunloop(0.5) // the flip's own slide settles
        let onKnob = knobCenter(of: toggle)
        state.actionPhase.finish(.failure, message: "Could not save")
        state.apskSetValueProgrammatically(false) // Crystal puts the old value back
        XCTAssertEqual(toggle.state, .off)
        var positions: [CGFloat] = []
        let end = Date().addingTimeInterval(0.5)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.016))
            positions.append(knobCenter(of: toggle))
        }
        let offKnob = try XCTUnwrap(positions.last)
        XCTAssertLessThan(offKnob, onKnob - 4, "the knob ended where it started")
        let between = Set(positions.filter { $0 < onKnob - 1 && $0 > offKnob + 1 }.map { Int($0.rounded()) })
        XCTAssertGreaterThanOrEqual(between.count, 3, "the knob jumped instead of sliding: \(positions)")
        window.orderOut(nil)
    }

    func testFailedActionCrossFadesWithReduceMotion() throws {
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: true, overrides: systemSwitchStyle(), actionToken: 0)
        view.reducesMotion = { true }
        let window = try hostInFrontmostWindow(view, appearance: .aqua)
        let toggle = try XCTUnwrap(view.well).toggle
        pumpMainRunloop(0.2)
        state.actionPhase.runsActions = true
        state.actionPhase.finish(.failure, message: "Could not save")
        state.apskSetValueProgrammatically(false)
        XCTAssertEqual(toggle.state, .off)
        let fade = toggle.layer?.animation(forKey: kCATransition) as? CATransition
        XCTAssertEqual(fade?.type, .fade, "no cross-fade on the switch")
        XCTAssertEqual(fade?.duration ?? 0, 0.1, accuracy: 0.001)
        // A later value from the app while the error shows is not a revert:
        // it changes at once, with no cross-fade.
        toggle.layer?.removeAllAnimations()
        state.apskSetValueProgrammatically(true)
        XCTAssertEqual(toggle.state, .on)
        XCTAssertNil(toggle.layer?.animation(forKey: kCATransition), "a later set faded as a revert")
        window.orderOut(nil)
    }

    func testFailedActionShowsTheErrorColorOnTheSwitchUntilTheNextFlip() throws {
        let capture = try XCTUnwrap(windowServerCapture(), "CGWindowListCreateImage is not available")
        try requireCompositedScreen(capture)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: systemSwitchStyle(), actionToken: 0)
            let window = try hostInFrontmostWindow(view, appearance: appearance)
            let well = try XCTUnwrap(view.well)
            let swatch = NSView(frame: NSRect(x: 180, y: 40, width: 16, height: 16))
            swatch.wantsLayer = true
            window.contentView?.addSubview(swatch)
            // In the window first: before that, the swatch has the Mac's own
            // appearance, and light and dark have different system reds.
            swatch.effectiveAppearance.performAsCurrentDrawingAppearance { swatch.layer?.backgroundColor = NSColor.systemRed.cgColor }
            state.actionPhase.runsActions = true
            well.toggle.state = .on
            view.flipped(well.toggle)
            XCTAssertFalse(well.showsError)
            state.actionPhase.finish(.failure, message: "Could not save")
            state.apskSetValueProgrammatically(false)
            // The ring, just outside the track along its top edge.
            // The system red as this screen draws it (the swatch), so the
            // display's color profile drops out.
            func ringAndRed(_ image: NSBitmapImageRep) -> (ring: RGB, red: RGB) {
                (screenColor(image, at: well.convert(NSPoint(x: well.bounds.midX, y: 1), to: nil), in: window),
                 screenColor(image, at: NSPoint(x: swatch.frame.midX, y: swatch.frame.midY), in: window))
            }
            let image = try captureOnce(window, with: capture) { let c = ringAndRed($0); return distance(c.ring, c.red) < 0.02 }
            XCTAssertTrue(well.showsError)
            XCTAssertFalse(view.look.errorLine.isHidden, "the message still shows underneath")
            let (ring, red) = ringAndRed(image)
            // Light and dark system red are 0.04 apart on screen.
            XCTAssertLessThan(distance(ring, red), 0.02, "\(appearance.rawValue): ring \(ring) is not the system red \(red)")
            // The off track (knob at the leading end) over the tint reads red:
            // red leads green and blue.
            let trackPoint = NSPoint(x: well.bounds.maxX - APSKAppKitSwitchWell.markOutset - 8, y: well.bounds.midY)
            let track = screenColor(image, at: well.convert(trackPoint, to: nil), in: window)
            XCTAssertGreaterThan(track.red - max(track.green, track.blue), 0.08, "\(appearance.rawValue): track \(track) has no error tint")
            // The person flips again: the error color goes, on screen too.
            well.toggle.state = .on
            view.flipped(well.toggle)
            XCTAssertFalse(well.showsError)
            let cleared = try captureOnce(window, with: capture) { distance(ringAndRed($0).ring, red) > 0.2 }
            let ringAfter = ringAndRed(cleared).ring
            XCTAssertGreaterThan(distance(ringAfter, red), 0.2, "\(appearance.rawValue): the ring \(ringAfter) still reads red after the next flip")
            window.orderOut(nil)
        }
    }
}

// MARK: - Drawing as the person sees it

/// The test runner is never the active app (a runner with a locked screen
/// cannot be), and AppKit draws an inactive window's "on" switch gray.
/// These stand in for the frontmost app's key window.
private final class FrontmostTestApplication: NSApplication {
    override var isActive: Bool { true }
}

private final class FrontmostKeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

/// Swaps the process-wide app's class for the length of *test* only.
private func drawAsTheFrontmostApp(during test: XCTestCase) {
    let app = NSApplication.shared
    guard !(app is FrontmostTestApplication), let original = object_getClass(app) else { return }
    object_setClass(app, FrontmostTestApplication.self)
    test.addTeardownBlock { object_setClass(app, original) }
}

private func hostInFrontmostWindow(_ view: NSView, appearance: NSAppearance.Name) throws -> NSWindow {
    let window = FrontmostKeyWindow(contentRect: NSRect(x: 120, y: 120, width: 240, height: 80),
                                    styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: appearance)
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
    content.wantsLayer = true
    window.contentView = content
    view.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: view.intrinsicContentSize)
    content.addSubview(view)
    try OnScreenWindows.show(window)
    content.layoutSubtreeIfNeeded()
    return window
}

private struct RGB: CustomStringConvertible {
    let red: CGFloat, green: CGFloat, blue: CGFloat
    var description: String { String(format: "(%.2f, %.2f, %.2f)", red, green, blue) }
}

private func rgb(_ color: NSColor) -> RGB {
    let srgb = color.usingColorSpace(.sRGB) ?? color
    return RGB(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent)
}

private func distance(_ a: RGB, _ b: RGB) -> CGFloat {
    max(abs(a.red - b.red), abs(a.green - b.green), abs(a.blue - b.blue))
}

/// The color at *point* (window coordinates) in a window-server capture
/// of a borderless *window*.
private func screenColor(_ image: NSBitmapImageRep, at point: NSPoint, in window: NSWindow) -> RGB {
    let scale = CGFloat(image.pixelsWide) / window.frame.width
    return rgb(image.colorAt(x: Int(point.x * scale), y: Int((window.frame.height - point.y) * scale))!)
}

/// The first capture of *window* that *settled* accepts, taken half a second
/// from now at the earliest, so a state that does not last is caught, and 3
/// seconds later at the latest: a busy Mac can still be fading long after
/// the fade's own duration.
private func captureOnce(_ window: NSWindow, with capture: (NSWindow) -> CGImage?, settled: (NSBitmapImageRep) -> Bool) throws -> NSBitmapImageRep {
    pumpMainRunloop(0.5)
    let end = Date().addingTimeInterval(3)
    while true {
        pumpMainRunloop(0.05)
        let image = NSBitmapImageRep(cgImage: try XCTUnwrap(capture(window)))
        if settled(image) || Date() >= end { return image }
    }
}

/// The mean per-channel difference over *frame* (window coordinates)
/// between two window-server captures of the same borderless *window*.
private func meanChange(_ before: NSBitmapImageRep, _ after: NSBitmapImageRep, over frame: NSRect, in window: NSWindow) -> CGFloat {
    let scale = CGFloat(before.pixelsWide) / window.frame.width
    let top = Int((window.frame.height - frame.maxY) * scale)
    var total: CGFloat = 0, count = 0
    for y in top..<(top + Int(frame.height * scale)) {
        for x in Int(frame.minX * scale)..<Int(frame.maxX * scale) {
            let a = rgb(before.colorAt(x: x, y: y)!), b = rgb(after.colorAt(x: x, y: y)!)
            total += (abs(a.red - b.red) + abs(a.green - b.green) + abs(a.blue - b.blue)) / 3
            count += 1
        }
    }
    return total / CGFloat(max(count, 1))
}

/// The mean per-channel difference between two same-size rectangles
/// (window coordinates) of a window-server capture.
private func meanDifference(_ image: NSBitmapImageRep, _ first: NSRect, _ second: NSRect, in window: NSWindow) -> CGFloat {
    let scale = CGFloat(image.pixelsWide) / window.frame.width
    let columns = Int(first.width * scale), rows = Int(first.height * scale)
    var total: CGFloat = 0
    for row in 0..<rows {
        for column in 0..<columns {
            let offset = NSPoint(x: (CGFloat(column) + 0.5) / scale, y: (CGFloat(row) + 0.5) / scale)
            let a = screenColor(image, at: NSPoint(x: first.minX + offset.x, y: first.minY + offset.y), in: window)
            let b = screenColor(image, at: NSPoint(x: second.minX + offset.x, y: second.minY + offset.y), in: window)
            total += (abs(a.red - b.red) + abs(a.green - b.green) + abs(a.blue - b.blue)) / 3
        }
    }
    return total / CGFloat(max(columns * rows, 1))
}

/// The middle of the brightest run of pixels along the switch's middle row:
/// the knob, in points from the switch's leading edge.
private func knobCenter(of toggle: NSSwitch) -> CGFloat {
    let rep = toggle.bitmapImageRepForCachingDisplay(in: toggle.bounds)!
    toggle.cacheDisplay(in: toggle.bounds, to: rep)
    let row = rep.pixelsHigh / 2
    let lumas = (0..<rep.pixelsWide).map { x -> CGFloat in
        let c = rgb(rep.colorAt(x: x, y: row)!)
        return 0.299 * c.red + 0.587 * c.green + 0.114 * c.blue
    }
    let brightest = lumas.max() ?? 0
    let knob = lumas.indices.filter { lumas[$0] > brightest - 0.02 }
    let middle = CGFloat(knob.reduce(0, +)) / CGFloat(max(knob.count, 1))
    return middle * toggle.bounds.width / CGFloat(rep.pixelsWide)
}

private func mouseEvent(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                       pressure: type == .leftMouseDown ? 1 : 0)!
}

/// Hands queued events to AppKit for *seconds* (the test has no event loop).
private func dispatchEvents(for seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
    }
}

/// The window as the window server composites it (glass included). The
/// call is gone from the macOS 15 SDK's headers but still in CoreGraphics.
private func windowServerCapture() -> ((NSWindow) -> CGImage?)? {
    typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
    let createImage = unsafeBitCast(symbol, to: CreateImage.self)
    let includingWindow: UInt32 = 1 << 3, boundsIgnoreFraming: UInt32 = 1 << 0, bestResolution: UInt32 = 1 << 3
    return { window in
        createImage(.null, includingWindow, UInt32(window.windowNumber), boundsIgnoreFraming | bestResolution)?.takeRetainedValue()
    }
}

/// Writes *image* as a PNG into `APSK_TEST_CAPTURE_DIR` when it is set, so a
/// screen check that fails on another Mac leaves the pixels it read.
private func saveCapture(_ image: CGImage, named name: String) {
    guard let dir = ProcessInfo.processInfo.environment["APSK_TEST_CAPTURE_DIR"] else { return }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    try? data?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
}

/// Skips a screen test where the window server does not composite window
/// content, as on a Mac whose screen is locked: such a capture reads blank,
/// and comparing blank against blank would pass without checking anything.
/// Draws a solid magenta window and reads its middle pixel back.
private func requireCompositedScreen(_ capture: (NSWindow) -> CGImage?) throws {
    let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 40, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
    try OnScreenWindows.show(window)
    defer { window.orderOut(nil) }
    pumpMainRunloop(0.2)
    guard let image = capture(window) else {
        throw XCTSkip("the window server returned no image of a test window")
    }
    let rep = NSBitmapImageRep(cgImage: image)
    let c = rgb(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2) ?? .black)
    if !(c.red > 0.8 && c.green < 0.5 && c.blue > 0.8) { // magenta, after the display's color profile
        throw XCTSkip("this screen does not composite window content (a locked display reads \(c)), so on-screen pixels cannot be checked here")
    }
}

/// Records every state an effect is sent (effect seam F2b).
private final class StateRecordingEffect: APSKEffect {
    var receivedStates: [APSKEffectState] = []
    func attach(to layer: CALayer) {}
    func detach() {}
    func apply(state: APSKEffectState) { receivedStates.append(state) }
}

final class AppKitToggleEffectStateTests: XCTestCase {
    /// A failure that lands inside the 300 ms busy floor: Crystal puts the
    /// old value back at once, but the switch holds it until the outcome
    /// shows, then slides back with the error, and its effects get revert.
    func testAFailureInsideTheBusyFloorSlidesBackWithTheError() throws {
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: systemSwitchStyle(), actionToken: 0)
        view.reducesMotion = { false }
        let window = try hostInFrontmostWindow(view, appearance: .aqua)
        defer { window.orderOut(nil) }
        let toggle = try XCTUnwrap(view.well).toggle
        let effect = StateRecordingEffect()
        view.wantsLayer = true
        let layer = try XCTUnwrap(view.layer)
        APSKEffectHost.attach(effect, named: "recording", to: layer)
        state.actionPhase.effectStates.add(layer)
        state.actionPhase.runsActions = true
        toggle.state = .on
        view.flipped(toggle)
        let start = Date()
        while state.actionPhase.phase != .busy && Date().timeIntervalSince(start) < 1 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
        }
        pumpMainRunloop(0.05)
        state.actionPhase.finish(.failure, message: "Could not save")
        state.apskSetValueProgrammatically(false)
        XCTAssertEqual(state.actionPhase.phase, .busy)
        XCTAssertEqual(toggle.state, .on, "the switch holds its value while busy is on screen")
        pumpMainRunloop(0.6)
        XCTAssertEqual(state.actionPhase.phase, .error)
        XCTAssertEqual(toggle.state, .off)
        XCTAssertEqual(effect.receivedStates, [.pending, .busy, .error, .revert, .error])
    }
}

/// Overrides that ask for AppKit's own NSSwitch (the `system` style).
private func systemSwitchStyle() -> ToggleOverrides {
    let overrides = ToggleOverrides()
    overrides.toggleStyle = "system"
    return overrides
}
#endif

#if os(macOS)
/// A button that counts how often its fitting size is read.
private final class FittingSizeCountingButton: NSButton {
    var fittingSizeReads = 0

    override var fittingSize: NSSize {
        fittingSizeReads += 1
        return super.fittingSize
    }
}
#endif
