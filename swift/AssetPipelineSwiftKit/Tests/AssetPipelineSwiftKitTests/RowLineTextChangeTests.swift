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

    /// A row line holding *image*, laid out at its own width.
    private func mountRow(holding image: NSView) -> APSKRowLineView {
        let line = APSKRowLineView(spacing: 8, verticalAlignment: 1, padding: NSEdgeInsetsZero)
        line.addSubview(image)
        let width = line.apRowNaturalWidth()
        line.frame = NSRect(x: 0, y: 0, width: width, height: line.apRowHeight(forWidth: width))
        line.layoutSubtreeIfNeeded()
        return line
    }

    /// An image with an exact width and an aspect ratio, and no height of
    /// its own (the tap-latency image row): the ratio gives its height,
    /// whichever was set first.
    func testExactWidthAndAspectRatioGiveTheHeight() {
        let pinnedFirst = NSImageView(frame: .zero)
        let widthPin = pinnedFirst.widthAnchor.constraint(equalToConstant: 32)
        widthPin.priority = NSLayoutConstraint.Priority(999)
        widthPin.isActive = true
        APSKLayout.setAspectRatio(16.0 / 9.0, on: pinnedFirst)
        let rowPinnedFirst = mountRow(holding: pinnedFirst)
        XCTAssertEqual(pinnedFirst.frame.width, 32, accuracy: 0.001)
        XCTAssertEqual(pinnedFirst.frame.height, 18, accuracy: 0.001)
        XCTAssertEqual(rowPinnedFirst.frame.height, 18, accuracy: 0.001)

        let ratioFirst = NSImageView(frame: .zero)
        APSKLayout.setAspectRatio(16.0 / 9.0, on: ratioFirst)
        let laterWidthPin = ratioFirst.widthAnchor.constraint(equalToConstant: 32)
        laterWidthPin.priority = NSLayoutConstraint.Priority(999)
        laterWidthPin.isActive = true
        _ = mountRow(holding: ratioFirst)
        XCTAssertEqual(ratioFirst.frame.width, 32, accuracy: 0.001)
        XCTAssertEqual(ratioFirst.frame.height, 18, accuracy: 0.001)
    }

    /// Whether *view* or a view inside it waits for a constraint update or a
    /// layout, as the visible-rows list asks after each patch
    /// (`ap_view_tree_asks_for_layout` in objc_bridge_visible_rows.m).
    private func treeAsksForLayout(_ view: NSView) -> Bool {
        view.needsUpdateConstraints || view.needsLayout || view.subviews.contains(where: treeAsksForLayout)
    }

    /// A new image of the same size landing in a row's image view (the
    /// tap-latency image row swaps 40 of them per tap) only changes what the
    /// view shows: nothing in the row asks for layout, so the list neither
    /// measures nor places the row, and every frame stays. An image of
    /// another size still asks, as `NSImageView` would.
    func testSameSizeImageLandingDoesNotMeasureTheRow() {
        let list = RecordingListView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let row = APSKRowLineView(spacing: 8, verticalAlignment: 1, padding: NSEdgeInsetsZero)
        let image = APSKAsyncImageView(frame: .zero)
        let widthPin = image.widthAnchor.constraint(equalToConstant: 32)
        widthPin.priority = NSLayoutConstraint.Priority(999)
        widthPin.isActive = true
        APSKLayout.setAspectRatio(16.0 / 9.0, on: image)
        row.addSubview(image)
        list.addSubview(row)
        APSKAsyncImageLoader.setImage(NSImage(size: NSSize(width: 64, height: 36)), on: image)
        let width = row.apRowNaturalWidth()
        row.frame = NSRect(x: 0, y: 0, width: width, height: row.apRowHeight(forWidth: width))
        list.layoutSubtreeIfNeeded()
        XCTAssertTrue(row.apRowSizeMayHaveChanged())
        list.rowsAskingForMeasure.removeAll()
        XCTAssertFalse(treeAsksForLayout(row), "the mounted row still asks for layout")
        let imageFrame = image.frame
        let rowFrame = row.frame

        let landed = NSImage(size: NSSize(width: 64, height: 36))
        APSKAsyncImageLoader.setImage(landed, on: image)
        XCTAssertTrue(image.image === landed, "the new image is not shown")
        XCTAssertFalse(image.needsLayout, "a same-size image asked for layout")
        XCTAssertFalse(treeAsksForLayout(row), "a same-size image made the row ask to be measured")
        XCTAssertTrue(list.rowsAskingForMeasure.isEmpty)
        XCTAssertFalse(row.apRowSizeMayHaveChanged())
        list.layoutSubtreeIfNeeded()
        XCTAssertEqual(image.frame, imageFrame)
        XCTAssertEqual(row.frame, rowFrame)

        APSKAsyncImageLoader.setImage(NSImage(size: NSSize(width: 32, height: 18)), on: image)
        XCTAssertTrue(treeAsksForLayout(row), "an image of another size never asked for layout")
    }
}
#endif
