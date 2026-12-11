// DrawnLabelLayerTests — the drawn label's own layer (`APSKDrawnLabelLayer`,
// AppKitRowLine.swift) keeps the picture of its text through a scroll: a
// request for a part already drawn is left out, and every request the
// picture cannot answer still draws (a new text, size, scale or appearance;
// a discarded picture; a part not drawn yet, as for a label first drawn
// while only partly in view). Each test works on the label's layer off
// screen and reads its pixels with `render(in:)`; the "Upright in a window"
// tests build a borderless window that is never put on screen and render
// its whole layer tree (they run on the minis with the other window tests).

#if os(macOS)
import AppKit
import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

/// A flipped parent view, as a row line is.
private final class FlippedTestView: NSView {
    override var isFlipped: Bool { true }
}

final class DrawnLabelLayerTests: XCTestCase {
    private var label: APSKDrawnLabel!

    private var layer: APSKDrawnLabelLayer {
        guard let layer = label.layer as? APSKDrawnLabelLayer else {
            fatalError("the drawn label has no keeping layer")
        }
        return layer
    }

    /// A label at the width of its text on one line, at one pixel per point.
    override func setUp() {
        super.setUp()
        label = APSKAppKitLabel.makeDrawn(overrides: LabelOverrides())
        label.setText("Row 3 · item 21")
        label.frame = NSRect(origin: .zero, size: label.intrinsicContentSize)
        layer.contentsScale = 1
    }

    /// Draws the label once, all of it, and returns its layer.
    @discardableResult
    private func drawOnce() -> APSKDrawnLabelLayer {
        layer.displayIfNeeded()
        XCTAssertFalse(layer.needsDisplay(), "the first display should leave no request waiting")
        XCTAssertNotNil(layer.contents)
        return layer
    }

    /// Draws only *rect* of the label, as a display limited to the part of
    /// a view in its visible rect does: the layer draws into a context
    /// clipped to that part and keeps the result as its picture. Core
    /// Animation's own pending display (from `setText`) is left as it was,
    /// so a test reads the gate's answer through `pictureIsMissing(in:)`.
    private func drawOnly(_ rect: CGRect) {
        let context = bitmapContext(for: layer.bounds)
        context.clip(to: rect)
        layer.draw(in: context)
        layer.contents = context.makeImage()
        layer.labelAskedForDisplay = false
    }

    private func bitmapContext(for bounds: CGRect) -> CGContext {
        let width = Int(ceil(bounds.width)), height = Int(ceil(bounds.height))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { fatalError("no bitmap context for \(bounds)") }
        return context
    }

    /// How many pixels hold ink (any alpha) in the columns *columns* of
    /// the layer as `render(in:)` draws it on a clear background.
    private func inkedPixelCount(columns: Range<Int>) -> Int {
        let context = bitmapContext(for: layer.bounds)
        layer.render(in: context)
        guard let data = context.data else { return 0 }
        let width = context.width, height = context.height
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var count = 0
        for y in 0..<height {
            for x in columns where x < width && bytes[(y * width + x) * 4 + 3] > 0 {
                count += 1
            }
        }
        return count
    }

    // MARK: The picture is kept

    func testLabelUsesTheKeepingLayer() {
        XCTAssertTrue(label.layer is APSKDrawnLabelLayer)
    }

    func testFirstDisplayDrawsText() {
        drawOnce()
        XCTAssertEqual(layer.drawnRect, layer.bounds)
        XCTAssertGreaterThan(inkedPixelCount(columns: 0..<Int(layer.bounds.width)), 0)
    }

    func testRepeatRequestAfterDisplayIsDropped() {
        drawOnce()
        layer.setNeedsDisplay(layer.bounds)
        XCTAssertFalse(layer.needsDisplay())
        layer.setNeedsDisplay()
        XCTAssertFalse(layer.needsDisplay())
    }

    func testScrolledLabelKeepsItsPicture() {
        drawOnce()
        let picture = layer.contents as AnyObject?
        // What a scroll sends: the visible part of the label, already drawn.
        layer.setNeedsDisplay(layer.bounds.insetBy(dx: 0, dy: 2))
        layer.displayIfNeeded()
        XCTAssertTrue(layer.contents as AnyObject? === picture, "the scroll's request drew the label again")
    }

    // MARK: Collars: each request the picture cannot answer draws again

    func testNewTextAsksForANewPicture() {
        drawOnce()
        label.setText("Row 4 · item 22")
        XCTAssertTrue(layer.needsDisplay())
    }

    func testNewSizeAsksForANewPicture() {
        drawOnce()
        label.setFrameSize(NSSize(width: label.frame.width + 20, height: label.frame.height))
        XCTAssertTrue(layer.needsDisplay())
    }

    func testNewBackingScaleAsksForANewPicture() {
        drawOnce()
        label.viewDidChangeBackingProperties()
        XCTAssertTrue(layer.needsDisplay())
    }

    func testNewAppearanceAsksForANewPicture() {
        drawOnce()
        label.viewDidChangeEffectiveAppearance()
        XCTAssertTrue(layer.needsDisplay())
    }

    func testNeedsDisplaySetFromOutsideAsksForANewPicture() {
        drawOnce()
        label.needsDisplay = true
        XCTAssertTrue(layer.needsDisplay())
    }

    /// One view that overrides `needsDisplay` makes AppKit walk the whole
    /// view tree on every display pass of its window, presses included.
    func testLabelKeepsAppKitsNeedsDisplay() {
        for selector in [#selector(getter: NSView.needsDisplay), #selector(setter: NSView.needsDisplay)] {
            XCTAssertEqual(
                APSKDrawnLabel.instanceMethod(for: selector), NSView.instanceMethod(for: selector),
                "the drawn label overrides \(selector)")
        }
    }

    func testDiscardedPictureIsDrawnAgain() {
        drawOnce()
        layer.contents = nil
        layer.setNeedsDisplay(layer.bounds)
        XCTAssertTrue(layer.needsDisplay())
        layer.displayIfNeeded()
        XCTAssertNotNil(layer.contents)
        XCTAssertGreaterThan(inkedPixelCount(columns: 0..<Int(layer.bounds.width)), 0)
    }

    func testRequestOutsideTheDrawnPartIsKept() {
        // The top half drawn, as for a label at the bottom edge of a list.
        let half = layer.bounds.height / 2
        drawOnly(CGRect(x: 0, y: 0, width: layer.bounds.width, height: half))
        XCTAssertTrue(layer.pictureIsMissing(in: CGRect(x: 0, y: half, width: layer.bounds.width, height: half)))
        XCTAssertFalse(layer.pictureIsMissing(in: CGRect(x: 0, y: 0, width: layer.bounds.width, height: half)))
    }

    func testNewTextForgetsThePartDrawnBefore() {
        drawOnce()
        // New text while the label is half scrolled out: only the visible
        // top half is drawn with it.
        label.setText("Row 4 · item 22")
        let half = layer.bounds.height / 2
        drawOnly(CGRect(x: 0, y: 0, width: layer.bounds.width, height: half))
        // Scrolled fully in: the bottom half still shows the old text.
        XCTAssertTrue(layer.pictureIsMissing(in: CGRect(x: 0, y: half, width: layer.bounds.width, height: half)))
    }

    func testClippedFirstDrawFillsInWhenScrolledIn() {
        let width = Int(layer.bounds.width)
        let half = width / 2
        // First drawn with only its left half in view: the right half is blank.
        // (Split by columns: the ink of one line of text lies along it.)
        drawOnly(CGRect(x: 0, y: 0, width: CGFloat(half), height: layer.bounds.height))
        XCTAssertGreaterThan(inkedPixelCount(columns: 0..<half), 0)
        XCTAssertEqual(inkedPixelCount(columns: half..<width), 0)

        // Scrolled fully into view: the request for the whole label draws it.
        XCTAssertTrue(layer.pictureIsMissing(in: layer.bounds))
        layer.setNeedsDisplay(layer.bounds)
        layer.displayIfNeeded()
        XCTAssertGreaterThan(inkedPixelCount(columns: half..<width), 0)
        XCTAssertTrue(layer.drawnRect.contains(layer.bounds))

        // Now all drawn, the next scroll's request is left out.
        layer.setNeedsDisplay(layer.bounds)
        XCTAssertFalse(layer.needsDisplay())
    }

    // MARK: The text is drawn into a bitmap of the label's own

    /// Whether the layer shows a bitmap the label made (`picture`), not a
    /// backing store Core Animation drew into.
    private var showsTheLabelsBitmap: Bool {
        guard let contents = layer.contents else { return false }
        return CFGetTypeID(contents as CFTypeRef) == CGImage.typeID
    }

    func testDisplayShowsTheLabelsOwnBitmap() {
        drawOnce()
        XCTAssertTrue(showsTheLabelsBitmap, "a text that fits on one line skips the backing store")
        XCTAssertEqual(layer.drawnRect, layer.bounds)
    }

    func testTextExactlyAsWideAsTheLabelIsABitmap() {
        label.frame.size.width = label.oneLineWidth
        XCTAssertNotNil(label.picture(size: label.bounds.size, scale: 1))
    }

    func testTextHalfAPointWiderThanTheLabelIsABitmap() {
        label.frame.size.width = label.oneLineWidth - 0.5
        XCTAssertNotNil(label.picture(size: label.bounds.size, scale: 1))
    }

    func testTextOnePointWiderThanTheLabelIsDrawnByTheBackingStore() {
        label.frame.size.width = label.oneLineWidth - 1
        XCTAssertNil(label.picture(size: label.bounds.size, scale: 1))
        layer.displayIfNeeded()
        XCTAssertNotNil(layer.contents)
        XCTAssertFalse(showsTheLabelsBitmap, "a truncated text keeps the attributed-string path")
    }

    func testEmptyTextHasNoBitmap() {
        label.setText("")
        XCTAssertNil(label.picture(size: CGSize(width: 40, height: 16), scale: 1))
    }

    func testStruckThroughTextHasNoBitmap() {
        let overrides = LabelOverrides()
        overrides.strikethrough = NSNumber(value: true)
        let struck = APSKAppKitLabel.makeDrawn(overrides: overrides)
        struck.setText("Done")
        struck.frame = NSRect(origin: .zero, size: struck.intrinsicContentSize)
        XCTAssertNil(struck.picture(size: struck.bounds.size, scale: 1))
    }

    func testBitmapHasThePixelSizeOfTheLabelAtItsScale() {
        let size = label.bounds.size
        let image = label.picture(size: size, scale: 2)
        XCTAssertEqual(image?.width, Int(ceil(size.width * 2)))
        XCTAssertEqual(image?.height, Int(ceil(size.height * 2)))
    }

    func testZeroSizeHasNoBitmap() {
        XCTAssertNil(label.picture(size: .zero, scale: 2))
    }

    func testZeroScaleHasNoBitmap() {
        XCTAssertNil(label.picture(size: label.bounds.size, scale: 0))
    }

    func testLabelMovesFromTheBackingStoreToItsBitmapAndBack() {
        let fullWidth = label.oneLineWidth
        label.frame.size.width = fullWidth - 1
        layer.displayIfNeeded()
        XCTAssertFalse(showsTheLabelsBitmap)
        XCTAssertEqual(layer.drawnRect, layer.bounds)
        label.frame.size.width = fullWidth
        layer.displayIfNeeded()
        XCTAssertTrue(showsTheLabelsBitmap)
        XCTAssertEqual(layer.drawnRect, layer.bounds)
        label.frame.size.width = fullWidth - 1
        layer.displayIfNeeded()
        XCTAssertFalse(showsTheLabelsBitmap)
        XCTAssertEqual(layer.drawnRect, layer.bounds)
    }

    // MARK: Upright in a window

    /// The window's whole layer tree rendered from its root, as the
    /// compositor shows it, and the label's area in it. The window is never
    /// put on screen.
    private func renderedLabelRowSums(flippedParent: Bool, scale: CGFloat, truncated: Bool = false) -> (rowSums: [Int], isBitmap: Bool) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 80), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
        content.wantsLayer = true
        window.contentView = content
        let parent: NSView = flippedParent ? FlippedTestView(frame: NSRect(x: 10, y: 10, width: 260, height: 50))
                                           : NSView(frame: NSRect(x: 10, y: 10, width: 260, height: 50))
        parent.wantsLayer = true
        content.addSubview(parent)
        let overrides = LabelOverrides()
        let windowLabel = APSKAppKitLabel.makeDrawn(overrides: overrides)
        windowLabel.setText("TTTT")
        parent.addSubview(windowLabel)
        windowLabel.frame = NSRect(x: 5, y: 5, width: windowLabel.oneLineWidth - (truncated ? 1 : 0), height: windowLabel.lineHeight)
        guard let labelLayer = windowLabel.layer as? APSKDrawnLabelLayer else {
            XCTFail("the drawn label has no keeping layer")
            return ([], false)
        }
        labelLayer.contentsScale = scale
        labelLayer.setNeedsDisplay()
        window.displayIfNeeded()
        labelLayer.displayIfNeeded()
        var root: CALayer = labelLayer
        while let above = root.superlayer { root = above }
        let width = Int(ceil(root.bounds.width * scale)), height = Int(ceil(root.bounds.height * scale))
        let context = bitmapContext(for: CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        root.render(in: context)
        let area = root.convert(labelLayer.bounds, from: labelLayer)
        // Ink is a pixel that differs from the window's background (the
        // first pixel, outside the label): the window renders opaque.
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        let top = Int(CGFloat(height) - area.maxY * scale), bottom = Int(CGFloat(height) - area.minY * scale)
        let rowSums = (max(top, 0)..<min(bottom, height)).map { y in
            (Int(area.minX * scale)..<min(Int(area.maxX * scale), width)).reduce(0) { sum, x in
                sum + (0..<4).reduce(0) { $0 + abs(Int(bytes[(y * width + x) * 4 + $1]) - Int(bytes[$1])) }
            }
        }
        let isBitmap = labelLayer.contents.map { CFGetTypeID($0 as CFTypeRef) == CGImage.typeID } ?? false
        return (rowSums, isBitmap)
    }

    /// A "T" is upright when its crossbar, the row with the most ink, is
    /// the top row of its ink (top-down rows).
    private func assertUpright(_ rowSums: [Int], _ message: String, line: UInt = #line) {
        let inked = rowSums.indices.filter { rowSums[$0] > 0 }
        guard let first = inked.first, let last = inked.last, let heaviest = rowSums.indices.max(by: { rowSums[$0] < rowSums[$1] })
        else { return XCTFail("no ink: \(message)", line: line) }
        XCTAssertLessThan(inked.count, rowSums.count, "every row reads as ink: \(message)", line: line)
        XCTAssertLessThan(heaviest - first, last - heaviest, "the crossbar is not on top: \(message)", line: line)
    }

    func testBitmapLabelIsUprightUnderAFlippedParent() {
        for scale in [CGFloat(1), 2] {
            let (rowSums, isBitmap) = renderedLabelRowSums(flippedParent: true, scale: scale)
            XCTAssertTrue(isBitmap)
            assertUpright(rowSums, "flipped parent at \(scale)x")
        }
    }

    func testBitmapLabelIsUprightUnderAnUnflippedParent() {
        for scale in [CGFloat(1), 2] {
            let (rowSums, isBitmap) = renderedLabelRowSums(flippedParent: false, scale: scale)
            XCTAssertTrue(isBitmap)
            assertUpright(rowSums, "unflipped parent at \(scale)x")
        }
    }

    /// A truncated label keeps the backing store; rendered the same way it
    /// reads upright, so the check itself reads orientation correctly.
    func testBackingStoreLabelIsUprightInTheSameRender() {
        let (rowSums, isBitmap) = renderedLabelRowSums(flippedParent: true, scale: 1, truncated: true)
        XCTAssertFalse(isBitmap)
        assertUpright(rowSums, "backing store under a flipped parent")
    }

    // MARK: Where the text lands

    /// The ink box (top-down rows and columns, in pixels of the label's
    /// area) of "Row 3 gyp" rendered in a never-shown window at *scale*,
    /// *extraWidth* points wider than its text, aligned by *alignment*
    /// (nil, "center" or "trailing"), drawn by its bitmap or, with
    /// *usesBitmap* false, by the backing store and `draw(_:)` (the layer
    /// loses its label, which is the fallback a layer without one takes).
    private func renderedInkBox(scale: CGFloat, extraWidth: CGFloat, alignment: String?, usesBitmap: Bool)
        -> (rows: ClosedRange<Int>, columns: ClosedRange<Int>)? {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 80), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
        content.wantsLayer = true
        window.contentView = content
        let parent = FlippedTestView(frame: NSRect(x: 10, y: 10, width: 260, height: 50))
        parent.wantsLayer = true
        content.addSubview(parent)
        let overrides = LabelOverrides()
        overrides.textAlignment = alignment
        let windowLabel = APSKAppKitLabel.makeDrawn(overrides: overrides)
        windowLabel.setText("Row 3 gyp")
        parent.addSubview(windowLabel)
        windowLabel.frame = NSRect(x: 5, y: 5, width: windowLabel.oneLineWidth + extraWidth, height: windowLabel.lineHeight)
        guard let labelLayer = windowLabel.layer as? APSKDrawnLabelLayer else { return nil }
        if !usesBitmap { labelLayer.label = nil }
        labelLayer.contentsScale = scale
        labelLayer.setNeedsDisplay()
        window.displayIfNeeded()
        labelLayer.displayIfNeeded()
        let isBitmap = labelLayer.contents.map { CFGetTypeID($0 as CFTypeRef) == CGImage.typeID } ?? false
        XCTAssertEqual(isBitmap, usesBitmap)
        var root: CALayer = labelLayer
        while let above = root.superlayer { root = above }
        let width = Int(ceil(root.bounds.width * scale)), height = Int(ceil(root.bounds.height * scale))
        let context = bitmapContext(for: CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        root.render(in: context)
        let area = root.convert(labelLayer.bounds, from: labelLayer)
        // Ink is a pixel that differs from the window's background (the
        // first pixel, outside the label): the window renders opaque.
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        let top = max(Int(floor(CGFloat(height) - area.maxY * scale)), 0)
        let bottom = min(Int(ceil(CGFloat(height) - area.minY * scale)), height)
        let left = max(Int(floor(area.minX * scale)), 0), right = min(Int(ceil(area.maxX * scale)), width)
        var rows: [Int] = [], columns: [Int] = []
        for y in top..<bottom {
            for x in left..<right where (0..<4).contains(where: { bytes[(y * width + x) * 4 + $0] != bytes[$0] }) {
                rows.append(y - top)
                columns.append(x - left)
            }
        }
        guard let firstRow = rows.min(), let lastRow = rows.max(), let firstColumn = columns.min(), let lastColumn = columns.max()
        else { return nil }
        // Text never fills its whole label: a box as large as the area
        // means the measurement read the background as ink.
        XCTAssertLessThan(lastRow - firstRow + 1, bottom - top, "the ink box fills the label's height")
        XCTAssertLessThan(lastColumn - firstColumn + 1, right - left, "the ink box fills the label's width")
        return (firstRow...lastRow, firstColumn...lastColumn)
    }

    /// The bitmap puts the ink where the backing store and `draw(_:)` put
    /// it, to within a pixel, at each scale, a fractional width and each
    /// alignment.
    func testBitmapPlacesTheTextWhereDrawPlacesIt() {
        let cases: [(scale: CGFloat, extraWidth: CGFloat, alignment: String?)] = [
            (1, 0, nil), (2, 0, nil), (2, 10.25, nil),
            (1, 40, "center"), (2, 40, "center"), (2, 10.25, "center"),
            (1, 40, "trailing"), (2, 40, "trailing"), (2, 10.25, "trailing"),
        ]
        for testCase in cases {
            let name = "\(testCase.scale)x, +\(testCase.extraWidth) pt, \(testCase.alignment ?? "leading")"
            guard let bitmap = renderedInkBox(scale: testCase.scale, extraWidth: testCase.extraWidth, alignment: testCase.alignment, usesBitmap: true),
                  let drawn = renderedInkBox(scale: testCase.scale, extraWidth: testCase.extraWidth, alignment: testCase.alignment, usesBitmap: false)
            else {
                XCTFail("no ink: \(name)")
                continue
            }
            XCTAssertLessThanOrEqual(abs(bitmap.rows.lowerBound - drawn.rows.lowerBound), 1, name)
            XCTAssertLessThanOrEqual(abs(bitmap.rows.upperBound - drawn.rows.upperBound), 1, name)
            XCTAssertLessThanOrEqual(abs(bitmap.columns.lowerBound - drawn.columns.lowerBound), 1, name)
            XCTAssertLessThanOrEqual(abs(bitmap.columns.upperBound - drawn.columns.upperBound), 1, name)
        }
    }
}
#endif
