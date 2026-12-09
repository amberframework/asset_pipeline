// DrawnLabelLayerTests — the drawn label's own layer (`APSKDrawnLabelLayer`,
// AppKitRowLine.swift) keeps the picture of its text through a scroll: a
// request for a part already drawn is left out, and every request the
// picture cannot answer still draws (a new text, size, scale or appearance;
// a discarded picture; a part not drawn yet, as for a label first drawn
// while only partly in view). No window is opened: each test works on the
// label's layer off screen and reads its pixels with `render(in:)`.

#if os(macOS)
import AppKit
import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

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
}
#endif
