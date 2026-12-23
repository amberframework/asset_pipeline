// AppKitMarqueeCopy — one copy of a `UI::Marquee`'s items on macOS, drawn
// as one line of text whose whole bounds are always drawn.
//
// The marquee strip slides with a Core Animation transform that AppKit never
// sees, and AppKit draws a view only within its visible rect. A plain label
// whose text lies outside the marquee's window when it is drawn would stay
// blank as the slide brings it in. This view draws its text over its full
// bounds into its own layer's contents (`updateLayer`), at mount and again
// whenever its size, appearance or backing scale changes, so every part of
// the strip shows its text for the whole loop.
//
// The items sit in one line, each wrapped in First Strong Isolate and Pop
// Directional Isolate, so right-to-left items keep their order, on the
// strip's base writing direction. Each joining space is widened to the
// item spacing plus the whole-point rounding a separate label would add, so
// the copy looks like separate labels `gap` points apart in a stack.

#if os(macOS)
import AppKit
import Foundation

/// The text of one marquee copy: the items isolated and joined by spaces
/// widened to the item spacing.
enum APSKMarqueeCopyText {
    static let firstStrongIsolate = "\u{2068}"
    static let popDirectionalIsolate = "\u{2069}"

    static func make(items: [String], gap: CGFloat, font: NSFont, color: NSColor, direction: NSWritingDirection) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = direction
        paragraph.lineBreakMode = .byClipping
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
        let text = NSMutableAttributedString()
        for (index, item) in items.enumerated() {
            let isolated = NSAttributedString(string: firstStrongIsolate + item + popDirectionalIsolate, attributes: attributes)
            text.append(isolated)
            guard index < items.count - 1 else { continue }
            let itemWidth = NSAttributedString(string: item, attributes: attributes).size().width
            let join = NSMutableAttributedString(string: " ", attributes: attributes)
            let spaceWidth = join.size().width
            join.addAttribute(.kern, value: gap + itemWidth.rounded(.up) - itemWidth - spaceWidth, range: NSRange(location: 0, length: 1))
            text.append(join)
        }
        return text
    }
}

/// One marquee copy: a plain view that draws its text over its whole
/// bounds into its layer's contents, never only the part inside a clipping
/// ancestor. It has no subviews, so AppKit draws nothing over it.
final class APSKMarqueeCopyView: NSView {
    let text: NSAttributedString
    let isFirstCopy: Bool
    private let textSize: NSSize
    /// The size, scale and appearance the contents were last drawn for, so a
    /// layout pass that changes nothing draws nothing.
    private var drawnKey: String = ""

    init(text: NSAttributedString, isFirstCopy: Bool) {
        self.text = text
        self.isFirstCopy = isFirstCopy
        let measured = text.size()
        // A label's alignment rect: its text rounded up to whole points.
        textSize = NSSize(width: measured.width.rounded(.up), height: measured.height.rounded(.up))
        super.init(frame: NSRect(origin: .zero, size: textSize))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .vertical)
        setAccessibilityElement(isFirstCopy)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(text.string)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override var intrinsicContentSize: NSSize { textSize }

    override func updateLayer() {
        drawFullBounds()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        drawFullBounds()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        drawFullBounds()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        drawFullBounds()
    }

    /// The display scale: the window's, else the main screen's.
    private var displayScale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    /// Draws the text over the whole bounds into a bitmap at the display
    /// scale and appearance, and makes it the layer's contents.
    func drawFullBounds() {
        guard let layer else { return }
        let size = bounds.size
        let scale = displayScale
        let key = "\(size.width)x\(size.height)@\(scale) \(effectiveAppearance.name.rawValue)"
        guard key != drawnKey else { return }
        let pixelsWide = Int((size.width * scale).rounded(.up))
        let pixelsHigh = Int((size.height * scale).rounded(.up))
        guard pixelsWide > 0, pixelsHigh > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            text.draw(at: .zero)
        }
        NSGraphicsContext.restoreGraphicsState()
        layer.contentsScale = scale
        layer.contents = context.makeImage()
        drawnKey = key
    }

    static func make(items: [String], gap: CGFloat, isFirstCopy: Bool) -> APSKMarqueeCopyView {
        // The look of a default `UI::Label` on macOS (APSKAppKitLabel.make):
        // the body font and the primary label color.
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let direction: NSWritingDirection = NSApp?.userInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
        let text = APSKMarqueeCopyText.make(items: items, gap: gap, font: font, color: .labelColor, direction: direction)
        return APSKMarqueeCopyView(text: text, isFirstCopy: isFirstCopy)
    }
}

/// Makes one marquee copy (`APSKMarqueeCopyView`). `cItems` holds the
/// items separated by U+001F; `copyIndex` 0 is the copy assistive
/// technology reads; every later copy is a repeat it skips. Returns a +1
/// retained NSView.
/// Main thread only.
@_cdecl("apsk_make_appkit_marquee_copy")
public func apskMakeAppKitMarqueeCopy(_ cItems: UnsafePointer<CChar>, _ gap: Double, _ copyIndex: Int32) -> UnsafeMutableRawPointer {
    let items = String(cString: cItems).components(separatedBy: "\u{1F}")
    let field = APSKMarqueeCopyView.make(items: items, gap: CGFloat(gap), isFirstCopy: copyIndex == 0)
    return Unmanaged.passRetained(field).toOpaque()
}
#endif
