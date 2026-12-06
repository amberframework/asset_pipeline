// RowLineTextChangeTests — a drawn label's new text in a list row line
// (AppKitRowLine.swift): a text of the same one-line width only redraws the
// label; the row and the list measure and place nothing (native-baseline
// PATTERN.md R1, R2, R6). A text of another width, or a row that is hidden,
// is measured as before. VoiceOver reads the new text, and the label's sizes
// follow its text size.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

/// Stands in for the visible-rows list (APRowListView in the bridge): it
/// records which rows asked to be measured.
private final class RecordingListView: NSView {
    var rowsAskingForMeasure: [NSView] = []

    override var isFlipped: Bool { true }

    @objc(apRowFitChanged:) func apRowFitChanged(_ row: NSView) {
        rowsAskingForMeasure.append(row)
    }
}

/// Stands in for NSWorkspace's two assistive-app flags (the cache spec):
/// AppKit says not to make or subclass an NSWorkspace.
private final class AssistiveSettings: NSObject {
    @objc dynamic var voiceOverOn = false
    @objc dynamic var switchControlOn = false
}

final class RowLineTextChangeTests: XCTestCase {
    private var list: RecordingListView!
    private var row: APSKRowLineView!
    private var label: APSKDrawnLabel!
    private var control: NSView!

    /// A list with one row line: a drawn label and a fixed 60 x 22 control,
    /// laid out at the row's own width.
    private func mountRow(text: String, fontSize: NSNumber? = nil) {
        let overrides = LabelOverrides()
        overrides.fontSize = fontSize
        list = RecordingListView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        row = APSKRowLineView(spacing: 8, verticalAlignment: 1, padding: NSEdgeInsetsZero)
        label = APSKAppKitLabel.makeDrawn(overrides: overrides)
        label.setText(text)
        control = NSView(frame: .zero)
        control.widthAnchor.constraint(equalToConstant: 60).isActive = true
        control.heightAnchor.constraint(equalToConstant: 22).isActive = true
        row.addSubview(label)
        row.addSubview(control)
        list.addSubview(row)
        let width = row.apRowNaturalWidth()
        row.frame = NSRect(x: 0, y: 0, width: width, height: row.apRowHeight(forWidth: width))
        row.layoutSubtreeIfNeeded()
        // What mounting asked for is done: the list measured and placed it.
        XCTAssertTrue(row.apRowSizeMayHaveChanged())
        list.rowsAskingForMeasure.removeAll()
        row.needsLayout = false
        label.needsDisplay = false
    }

    /// Two texts that typeset to the same one-line width in the label's
    /// font (the same glyphs in another order), checked rather than assumed.
    private func sameWidthTexts() throws -> (String, String) {
        let first = "Row 3 · item 21"
        let second = "Row 3 · item 12"
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let widths = [first, second].map { ($0 as NSString).size(withAttributes: [.font: font]).width }
        guard abs(widths[0] - widths[1]) < 0.01 else {
            throw XCTSkip("the system font's digits are not tabular here (\(widths))")
        }
        return (first, second)
    }

    func testSameWidthTextOnlyRedrawsTheLabel() throws {
        let (first, second) = try sameWidthTexts()
        mountRow(text: first)
        let labelFrame = label.frame
        let controlFrame = control.frame
        let rowFrame = row.frame
        // AppKit tracks a view's display request only inside a window: a
        // window that is never shown.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(list)
        defer { withExtendedLifetime(window) { list.removeFromSuperview() } }
        label.needsDisplay = false
        row.needsLayout = false
        list.rowsAskingForMeasure.removeAll()

        label.setText(second)

        // The text is recorded and drawn again; nothing asks for layout.
        XCTAssertEqual(label.stringValue, second)
        XCTAssertTrue(label.needsDisplay)
        XCTAssertFalse(row.needsLayout, "a same-width text must not lay the row out")
        // The list hears of it once, and in its layout pass finds that the
        // row keeps its size, so it measures nothing.
        XCTAssertEqual(list.rowsAskingForMeasure.count, 1)
        XCTAssertFalse(row.apRowSizeMayHaveChanged())
        row.layoutSubtreeIfNeeded()
        XCTAssertEqual(label.frame, labelFrame)
        XCTAssertEqual(control.frame, controlFrame)
        XCTAssertEqual(row.frame, rowFrame)
    }

    func testTextIsTypesetOnceForTheCheckAndTheDraw() throws {
        let (first, second) = try sameWidthTexts()
        mountRow(text: first)
        let before = label.typesetCount
        label.setText(second)
        // Setting text adopts no line on the main thread (the patch stays short).
        XCTAssertEqual(label.typesetCount, before)
        XCTAssertFalse(row.apRowSizeMayHaveChanged())
        XCTAssertEqual(label.typesetCount, before + 1)
        // Drawing reuses the line the check typeset.
        let image = NSImage(size: label.bounds.size)
        image.lockFocusFlipped(true)
        label.draw(label.bounds)
        image.unlockFocus()
        XCTAssertEqual(label.typesetCount, before + 1)
    }

    func testNewTextBeforeAPendingPlacementMeasuresTheRow() throws {
        let (first, second) = try sameWidthTexts()
        mountRow(text: first)
        // The list measured the row outside a layout pass (placement
        // pending), then a patch set text: nothing placed to compare with.
        row.placeChildren()
        label.setText(second)
        XCTAssertTrue(row.apRowSizeMayHaveChanged())
    }

    func testNarrowerTextKeepsTheSlotAndOnlyRedraws() {
        mountRow(text: "Row 3 · item 21")
        let labelFrame = label.frame
        let controlFrame = control.frame
        label.setText("Row 3 · item 1")
        XCTAssertLessThan(label.oneLineWidth, labelFrame.width)
        XCTAssertFalse(row.needsLayout)
        XCTAssertFalse(row.apRowSizeMayHaveChanged(), "a text that fits its slot keeps the row's frames")
        row.layoutSubtreeIfNeeded()
        XCTAssertEqual(label.frame, labelFrame)
        XCTAssertEqual(control.frame, controlFrame)
    }

    func testWiderTextMeasuresTheRowAgain() {
        mountRow(text: "Row 3")
        label.setText("Row 3 · a much longer text than before")
        XCTAssertEqual(list.rowsAskingForMeasure.count, 1)
        XCTAssertTrue(row.apRowSizeMayHaveChanged(), "a wider text changes the row's size")
        // The list measures and places it: the label takes its new width.
        let width = row.apRowNaturalWidth()
        row.frame.size = NSSize(width: width, height: row.apRowHeight(forWidth: width))
        row.placeChildren()
        row.layoutSubtreeIfNeeded()
        XCTAssertEqual(label.frame.width, label.oneLineWidth, accuracy: 0.5)
        XCTAssertEqual(control.frame.minX, label.frame.maxX + 8, accuracy: 0.5)
    }

    func testAnotherChildChangeStillMeasuresTheRow() throws {
        let (first, second) = try sameWidthTexts()
        mountRow(text: first)
        row.childFitChanged()
        label.setText(second)
        XCTAssertTrue(row.apRowSizeMayHaveChanged())
        // Asked once: once the row is placed, the next check has nothing new.
        row.layoutSubtreeIfNeeded()
        XCTAssertFalse(row.apRowSizeMayHaveChanged())
    }

    func testHiddenRowIsMeasuredAsForAnyChange() throws {
        let (first, second) = try sameWidthTexts()
        mountRow(text: first)
        row.isHidden = true
        label.setText(second)
        // A hidden spare row asks for layout, so the list measures it when
        // it is shown again (measureIfAskedRow).
        XCTAssertTrue(row.needsLayout)
        XCTAssertTrue(row.apRowSizeMayHaveChanged())
    }

    func testVoiceOverReadsTheNewText() throws {
        let (first, second) = try sameWidthTexts()
        mountRow(text: first)
        // A window that is never shown: the label announces changes only
        // once it is in one.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(list)
        defer { withExtendedLifetime(window) { list.removeFromSuperview() } }
        let listening = APSKDrawnLabel.assistiveAppIsListening
        defer { APSKDrawnLabel.assistiveAppIsListening = listening }
        APSKDrawnLabel.assistiveAppIsListening = { true }
        let posts = label.valueChangePostCount
        XCTAssertTrue(label.isAccessibilityElement())
        XCTAssertEqual(label.accessibilityRole(), .staticText)
        XCTAssertEqual(label.accessibilityValue() as? String, first)
        label.setText(second)
        XCTAssertEqual(label.accessibilityValue() as? String, second)
        XCTAssertEqual(label.valueChangePostCount, posts + 1)
        // With no assistive app listening the patch posts nothing.
        APSKDrawnLabel.assistiveAppIsListening = { false }
        label.setText(first)
        XCTAssertEqual(label.valueChangePostCount, posts + 1)
        XCTAssertEqual(label.accessibilityValue() as? String, first)
    }

    /// The default flag is the KVO-kept cache, and the cache matches the
    /// workspace (reads system state only; no window).
    func testTheAssistiveAppFlagMatchesTheWorkspace() {
        // The cache starts from the source it observes (KVO .initial) and
        // follows its changes.
        let settings = AssistiveSettings()
        settings.voiceOverOn = true
        let cache = APSKAssistiveApps(observing: settings, voiceOver: \.voiceOverOn, switchControl: \.switchControlOn)
        XCTAssertTrue(cache.isListening, "the starting value is read at registration")
        settings.voiceOverOn = false
        XCTAssertFalse(cache.isListening)
        settings.switchControlOn = true
        XCTAssertTrue(cache.isListening)
        let workspace = NSWorkspace.shared
        XCTAssertEqual(APSKAssistiveApps.shared.isListening,
                       workspace.isVoiceOverEnabled || workspace.isSwitchControlEnabled)
        XCTAssertEqual(APSKDrawnLabel.assistiveAppIsListening(), APSKAssistiveApps.shared.isListening)
    }

    /// Labels typeset together (spread over the cores) get the same lines a
    /// label typesets alone, each once, and drawing reuses them.
    func testLabelsTypesetTogetherMatchOneAtATime() {
        let texts = (0..<8).map { "Row \($0) · item \($0 * 7 + 3)" }
        let together = texts.map { text -> APSKDrawnLabel in
            let label = APSKAppKitLabel.makeDrawn(overrides: LabelOverrides())
            label.setText(text)
            return label
        }
        XCTAssertTrue(together.allSatisfy(\.needsTypesetting))
        APSKDrawnLabel.typesetTogether(together)
        for (label, text) in zip(together, texts) {
            XCTAssertFalse(label.needsTypesetting)
            XCTAssertEqual(label.typesetCount, 1)
            let alone = APSKAppKitLabel.makeDrawn(overrides: LabelOverrides())
            alone.setText(text)
            XCTAssertEqual(label.oneLineWidth, alone.oneLineWidth)
            XCTAssertEqual(label.typesetCount, 1)
        }
        // Below the minimum the labels wait to be typeset when first asked.
        let few = (0..<(APSKDrawnLabel.concurrentTypesettingMinimum - 1)).map { index -> APSKDrawnLabel in
            let label = APSKAppKitLabel.makeDrawn(overrides: LabelOverrides())
            label.setText("Row \(index)")
            return label
        }
        APSKDrawnLabel.typesetTogether(few)
        XCTAssertTrue(few.allSatisfy(\.needsTypesetting))
    }

    /// A text set in a list row starts typesetting off the main thread; the
    /// row's check adopts that line (typeset once, the same width as a line
    /// typeset on the main thread).
    func testRowLabelTypesetsItsNewTextOffTheMainThread() throws {
        mountRow(text: "Row 3 · item 21")
        let before = label.typesetCount
        label.setText("Row 3 · item 2")
        XCTAssertTrue(label.hasALineInProgress)
        let deadline = Date().addingTimeInterval(2)
        while label.needsTypesetting && Date() < deadline { usleep(1_000) }
        XCTAssertFalse(label.needsTypesetting, "the background line finished")
        let finished = try XCTUnwrap(label.finishedLineInProgress)
        XCTAssertFalse(row.apRowSizeMayHaveChanged())
        XCTAssertTrue(label.adoptedLine === finished, "the check adopts the background line")
        XCTAssertEqual(label.typesetCount, before + 1)
        let alone = APSKAppKitLabel.makeDrawn(overrides: LabelOverrides())
        alone.setText("Row 3 · item 2")
        XCTAssertEqual(label.oneLineWidth, alone.oneLineWidth)
        XCTAssertFalse(alone.hasALineInProgress, "a label outside a row typesets when asked")
    }

    /// More row labels than there are drainers: every label's background
    /// line finishes, and the drainers stop once the list is empty.
    func testEveryRowLabelOfABigPatchGetsItsBackgroundLine() {
        let labelCount = APSKLineTypesetter.maximumDrainerCount * 6 + 1
        let rows = (0..<labelCount).map { index -> (APSKRowLineView, APSKDrawnLabel) in
            let row = APSKRowLineView(spacing: 8, verticalAlignment: 1, padding: NSEdgeInsetsZero)
            let label = APSKAppKitLabel.makeDrawn(overrides: LabelOverrides())
            label.setText("Row \(index) · item 0")
            row.addSubview(label)
            return (row, label)
        }
        let deadline = Date().addingTimeInterval(3)
        // No worker from an earlier test is still draining; the workers are
        // held while the patch runs, so the cap is reached every time.
        while APSKLineTypesetter.activeDrainerCount > 0 && Date() < deadline { usleep(1_000) }
        APSKLineTypesetter.queue.suspend()
        var isSuspended = true
        defer { if isSuspended { APSKLineTypesetter.queue.resume() } }
        for (index, entry) in rows.enumerated() { entry.1.setText("Row \(index) · item \(index * 7 + 1)") }
        XCTAssertTrue(rows.allSatisfy { $0.1.hasALineInProgress })
        XCTAssertEqual(APSKLineTypesetter.activeDrainerCount, APSKLineTypesetter.maximumDrainerCount,
                       "a big patch starts only maximumDrainerCount workers")
        APSKLineTypesetter.queue.resume()
        isSuspended = false
        while rows.contains(where: { $0.1.finishedLineInProgress == nil }) && Date() < deadline { usleep(1_000) }
        XCTAssertTrue(rows.allSatisfy { $0.1.finishedLineInProgress != nil }, "every queued line was typeset")
        while APSKLineTypesetter.activeDrainerCount > 0 && Date() < deadline { usleep(1_000) }
        XCTAssertEqual(APSKLineTypesetter.activeDrainerCount, 0)
    }

    func testSizesFollowTheTextSize() {
        mountRow(text: "Row 3 · item 21")
        let regularWidth = label.oneLineWidth
        let regularHeight = row.frame.height
        let regularLine = label.lineHeight
        mountRow(text: "Row 3 · item 21", fontSize: 22)
        XCTAssertGreaterThan(label.lineHeight, regularLine)
        XCTAssertGreaterThan(label.oneLineWidth, regularWidth)
        XCTAssertGreaterThan(row.frame.height, regularHeight)
        XCTAssertEqual(label.frame.height, label.lineHeight)
    }

    /// A row line holding an AppKit label field (a label carrying a digit
    /// roll) beside the fixed control, laid out at the row's own width.
    @discardableResult
    private func mountFieldRow(text: String, rolled: Bool = false) -> (NSTextField, APSKAppKitLabelState) {
        list = RecordingListView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        row = APSKRowLineView(spacing: 8, verticalAlignment: 1, padding: NSEdgeInsetsZero)
        let (field, state) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
        // A digit roll draws the text: the field measures it in the roll's
        // equal-width digits.
        if rolled { field.digitRollShowsOwnText(false) }
        control = NSView(frame: .zero)
        control.widthAnchor.constraint(equalToConstant: 60).isActive = true
        control.heightAnchor.constraint(equalToConstant: 22).isActive = true
        row.addSubview(field)
        row.addSubview(control)
        list.addSubview(row)
        let width = row.apRowNaturalWidth()
        row.frame = NSRect(x: 0, y: 0, width: width, height: row.apRowHeight(forWidth: width))
        row.layoutSubtreeIfNeeded()
        row.layoutSubtreeIfNeeded()
        XCTAssertTrue(row.apRowSizeMayHaveChanged())
        list.rowsAskingForMeasure.removeAll()
        return (field, state)
    }

    func testAFieldIsPlacedAtItsWholeOneLineCellWidth() {
        let (field, _) = mountFieldRow(text: "Taps: 3")
        let cellWidth = field.cell?.cellSize.width ?? 0
        XCTAssertGreaterThanOrEqual(field.frame.width, cellWidth - 0.5)
        XCTAssertEqual(control.frame.minX, field.frame.maxX + 8, accuracy: 0.5)
    }

    func testAWiderFieldTextMeasuresAndPlacesTheRowAgain() {
        let (field, _) = mountFieldRow(text: "Taps: 9")
        let widthBefore = field.frame.width
        field.stringValue = "Taps: 12345"
        XCTAssertTrue(list.rowsAskingForMeasure.contains { $0 === row }, "the row asked the list to measure it")
        let width = row.apRowNaturalWidth()
        row.frame = NSRect(x: 0, y: 0, width: width, height: row.apRowHeight(forWidth: width))
        row.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(field.frame.width, widthBefore)
        XCTAssertGreaterThanOrEqual(field.frame.width, (field.cell?.cellSize.width ?? 0) - 0.5)
        XCTAssertEqual(control.frame.minX, field.frame.maxX + 8, accuracy: 0.5)
    }

    func testASameWidthRolledDigitChangeLeavesTheRowUnmeasured() throws {
        let (field, state) = mountFieldRow(text: "Taps: 11", rolled: true)
        guard field.apskDigitRollMeasuresEqualWidthDigits else {
            throw XCTSkip("the label font has no equal-width digits here")
        }
        let fieldFrame = field.frame
        let controlFrame = control.frame
        state.apskSetText("Taps: 18")
        XCTAssertEqual(field.stringValue, "Taps: 18")
        XCTAssertTrue(list.rowsAskingForMeasure.isEmpty, "the row did not ask the list to measure it")
        XCTAssertFalse(row.apRowAsksForLayout(), "nothing in the row asks for layout")
        XCTAssertFalse(row.apRowSizeMayHaveChanged())
        XCTAssertEqual(field.frame, fieldFrame)
        XCTAssertEqual(control.frame, controlFrame)
    }

    func testANarrowerFieldTextKeepsItsSlot() {
        let (field, state) = mountFieldRow(text: "Taps: 12345")
        let fieldFrame = field.frame
        let controlFrame = control.frame
        state.apskSetText("Taps: 7")
        XCTAssertTrue(list.rowsAskingForMeasure.isEmpty, "a text that fits its slot measures nothing")
        XCTAssertFalse(row.apRowAsksForLayout())
        row.layoutSubtreeIfNeeded()
        XCTAssertEqual(field.frame, fieldFrame)
        XCTAssertEqual(control.frame, controlFrame)
    }
}
#endif
