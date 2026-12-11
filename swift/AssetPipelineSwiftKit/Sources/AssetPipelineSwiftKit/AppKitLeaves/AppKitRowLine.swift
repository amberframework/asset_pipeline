// AppKitRowLine — the rows of a list that mounts only its visible rows
// (`UI::AppKit::VisibleRows`), laid out by frame (view-layer plan,
// native-baseline PATTERN.md R2, R3, R4, R1).
//
// A list row (`UI::HStack`) is an `APSKRowLineView`: it places its children
// left to right at fixed frames in `layout()`, which AppKit runs only when
// the row's size changes or a child's fit changed. There is no Auto Layout
// between the children. A row line spans the list's width; its controls keep
// their own size, and the row's label takes the width left after them (its
// slot), so the label's size comes from the row, not from its text.
//
// A read-only label in a row line is an `APSKDrawnLabel`: a fixed-size view
// that draws its text itself. It typesets a text once (a cached `CTLine`),
// draws a one-line text into a bitmap of its own that its layer
// (`APSKDrawnLabelLayer`) shows as its contents (any other text into the
// layer's backing store, `.onSetNeedsDisplay`), and keeps the picture through a scroll
// instead of drawing it again for each visible-rect change; it has no
// constraint (R1). A new text is recorded and marked for display: in a row at its
// children's own width the new text starts typesetting on a background
// queue, the list's next layout pass adopts the finished line (or typesets
// the rest together), and only a text that outgrows the label's slot
// measures the row again; in a row as wide as the list, only a text whose
// size in its slot changes asks the row to place its children again.
// `NSTextField` stays for every other label.

#if os(macOS)
import AppKit
import CoreText
import Foundation

/// The backing layer of a drawn label: it keeps the picture of the text
/// until the label asks for a new one (a new text, size, scale or
/// appearance). AppKit also marks a view's layer for display each time a
/// scroll moves the view's visible rect; once the whole label is drawn,
/// that request would draw the same text again on every frame of the
/// scroll, so the layer leaves it out. A request the current picture cannot
/// answer still goes through: the layer has no picture (`contents` is nil,
/// as after the system discarded it), or the requested rect reaches past
/// the part drawn so far (a label first drawn while only partly in view).
///
/// The label's own `needsDisplay` and `setNeedsDisplay(_:)` are the only way
/// to ask for a new picture; a request made on the layer itself is
/// answered only when the picture cannot satisfy it. Unlike the
/// `NSViewBackingLayer` AppKit would make, this layer keeps the default
/// `contentsFormat` (no extended range for an EDR window); the label draws
/// sRGB text, which the default format holds.
final class APSKDrawnLabelLayer: CALayer {
    /// Set by the label when what it draws changed; cleared once drawn.
    var labelAskedForDisplay = true {
        didSet { if labelAskedForDisplay { drawnRect = .null } }
    }

    /// The part of the layer drawn since the label last asked for a new
    /// picture, in the layer's coordinates (`.null`: nothing drawn yet).
    private(set) var drawnRect = CGRect.null

    /// Whether a request for *rect* needs a new picture: the label asked
    /// for one, the layer has none, or *rect* is not all drawn yet.
    func pictureIsMissing(in rect: CGRect) -> Bool {
        if labelAskedForDisplay || contents == nil { return true }
        let wanted = rect.intersection(bounds)
        if wanted.isNull || wanted.isEmpty { return false }
        return !drawnRect.contains(wanted)
    }

    override func setNeedsDisplay() {
        guard pictureIsMissing(in: bounds) else { return }
        super.setNeedsDisplay()
    }

    override func setNeedsDisplay(_ rect: CGRect) {
        guard pictureIsMissing(in: rect) else { return }
        super.setNeedsDisplay(rect)
    }

    /// Records the part drawn: the context's clip is the area a display
    /// redraws (all of the layer, or the rects asked for).
    override func draw(in context: CGContext) {
        let clip = context.boundingBoxOfClipPath.intersection(bounds)
        if !clip.isNull { drawnRect = drawnRect.union(clip) }
        super.draw(in: context)
    }

    /// A text that fits on one line is drawn into a bitmap of the label's
    /// own and handed over as the contents (`APSKDrawnLabel.picture`),
    /// skipping the backing store Core Animation would prepare for each
    /// display: that preparation, not the text, was most of a label's
    /// display (about 35 to 55 us of 39 labels a tap on m4-mini-01, more
    /// while the window swaps images, row 28). Any other text keeps the
    /// backing store and `draw(_:)`.
    override func display() {
        // With no picture, nothing drawn earlier is left to keep.
        if contents == nil { drawnRect = .null }
        if let label = delegate as? APSKDrawnLabel, let picture = label.picture(size: bounds.size, scale: contentsScale, flipped: contentsAreFlipped()) {
            contents = picture
            drawnRect = bounds
        } else {
            super.display()
        }
        labelAskedForDisplay = false
    }
}

/// A read-only label that draws its text at a fixed size.
@objc(APSKDrawnLabel)
public final class APSKDrawnLabel: NSView {
    private var text = ""
    private let font: NSFont
    private let color: NSColor
    private let textAlignment: NSTextAlignment
    private let lineCap: Int
    private let strikethrough: Bool

    /// The text typeset on one line, made once per text.
    private var cachedLine: CTLine?
    /// The line being typeset off the main thread for the current text
    /// (a text set in a list row line), adopted when the line is first
    /// asked for if it is ready.
    private var lineInProgress: APSKLineInProgress?
    private var cachedOneLineWidth: CGFloat?
    /// The height measured for a width, cached per text.
    private var cachedHeight: (width: CGFloat, height: CGFloat)?

    /// How many lines this label adopted, one per text (specs).
    private(set) var typesetCount = 0

    /// The one-line width the label had when its row last placed it (nil:
    /// never placed). A new text that fits the placed slot on one line
    /// keeps every frame in the row, so the row and the list measure and
    /// place nothing (PATTERN.md R2, R6).
    var placedOneLineWidth: CGFloat?

    /// AppKit's label insets: text starts 2 pt in from each side, as in an
    /// `NSTextField` label, so the text sits where it did.
    static let sideInset: CGFloat = 2

    init(font: NSFont, color: NSColor, alignment: NSTextAlignment, lineCap: Int, strikethrough: Bool) {
        self.font = font
        self.color = color
        self.textAlignment = alignment
        self.lineCap = lineCap
        self.strikethrough = strikethrough
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        nil
    }

    public override var isFlipped: Bool { true }

    public override func makeBackingLayer() -> CALayer {
        let backing = APSKDrawnLabelLayer()
        backing.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        return backing
    }

    /// Asks for a new picture of the text. Every change to what the label
    /// shows goes through here; that holds because font, color, alignment,
    /// line cap and strikethrough are fixed at init. A property that can
    /// change later must call this when it does.
    private func drawAgain() {
        askLayerForDisplay()
        needsDisplay = true
    }

    /// Lets the layer draw again.
    private func askLayerForDisplay() {
        (layer as? APSKDrawnLabelLayer)?.labelAskedForDisplay = true
    }

    /// A request made on the label by anyone draws again, `needsDisplay =
    /// true` included: AppKit sends it here. `needsDisplay` itself keeps
    /// AppKit's own getter and setter. In a window holding a view that
    /// overrides the getter, AppKit walks the view tree on every display
    /// pass to ask it, which added about 1 ms to each press beside a
    /// 40-row list (effect_36_lit_button, m4-mini-02).
    public override func setNeedsDisplay(_ invalidRect: NSRect) {
        askLayerForDisplay()
        super.setNeedsDisplay(invalidRect)
    }

    /// A new size draws the text again (the layer would stretch the old
    /// picture otherwise).
    public override func setFrameSize(_ newSize: NSSize) {
        let sizeChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if sizeChanged { drawAgain() }
    }

    /// A screen with another scale draws the text again at that scale.
    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let scale = window?.backingScaleFactor, layer?.contentsScale != scale {
            layer?.contentsScale = scale
        }
        drawAgain()
    }

    /// The text the label shows (the same name an `NSTextField` uses).
    @objc public var stringValue: String {
        text
    }

    /// Sets new text. In a row at its children's own width (no spacer) the
    /// text starts typesetting off the main thread and its line is adopted
    /// in the list's next layout pass, as an `NSTextField` defers its size
    /// to the layout pass, so a patch that changes many labels only records
    /// their texts; there the row is measured again only when the new text
    /// no longer fits the label's slot on one line
    /// (`APSKRowLineView.apRowSizeMayHaveChanged`). In a row as wide as the
    /// list, a text that keeps the label's size in its slot (the same
    /// one-line width, or a fixed slot it still fits at the same height) is
    /// only drawn again; one that changes it asks the row to place its
    /// children again.
    func setText(_ newText: String) {
        guard newText != text else { return }
        let row = superview as? APSKRowLineView
        if let row, !row.spansList {
            replaceText(with: newText)
            startTypesetting()
            row.labelTextChanged(self)
            return
        }
        let width = bounds.width
        let oneLineBefore = cachedOneLineWidth
        let heightBefore = width > 0 ? height(forWidth: width) : nil
        replaceText(with: newText)
        guard let row else { return }
        let keepsHeight = heightBefore != nil && height(forWidth: width) == heightBefore
        if keepsHeight && oneLineBefore == oneLineWidth { return }
        // In a row as wide as the list (it holds a spacer) that keeps its
        // height, only the children move (the other labels' shares may
        // change, so the row's height is checked, not this label's);
        // otherwise the list measures the row again.
        if keepsHeight && row.spansList && row.apRowHeight(forWidth: row.bounds.width) == row.bounds.height {
            row.placeChildren()
        } else {
            row.childFitChanged()
        }
    }

    /// Holds *newText*, drops what was typeset for the old one and asks
    /// for a redraw.
    private func replaceText(with newText: String) {
        text = newText
        cachedLine = nil
        lineInProgress = nil
        cachedOneLineWidth = nil
        cachedHeight = nil
        drawAgain()
        // VoiceOver hears the new value, as it does for an NSTextField
        // label. Only while an assistive app listens: a tap changes 25
        // labels, and 25 posts cost about 0.3 ms of the patch (m4-mini-02,
        // rerender row). A label not yet in a window has no one to tell.
        if window != nil, Self.assistiveAppIsListening() {
            valueChangePostCount += 1
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }

    /// How many value changes the label announced (specs).
    private(set) var valueChangePostCount = 0

    /// Whether VoiceOver or Switch Control is on (they read label values
    /// as they change; other clients ask for the value when they need it).
    /// Read from a flag key-value observation keeps current, not from
    /// NSWorkspace on every label (25 reads a tap cost about 0.6 ms of the
    /// patch on m4-mini-02). Specs replace it.
    static var assistiveAppIsListening: () -> Bool = { APSKAssistiveApps.shared.isListening }

    private var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = textAlignment
        paragraph.lineBreakMode = lineCap == 1 ? .byTruncatingTail : .byWordWrapping
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        if strikethrough { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return attributes
    }

    private var attributedText: NSAttributedString {
        NSAttributedString(string: text, attributes: attributes)
    }

    /// The text on one line, typeset once per text.
    private var line: CTLine {
        if let cachedLine { return cachedLine }
        if let ready = lineInProgress?.finishedLine {
            adopt(ready)
            return ready
        }
        let made = APSKLineTypesetter.line(for: text, with: lineAttributes)
        adopt(made)
        return made
    }

    /// Typesets the current text on a background queue while the rest of
    /// the patch runs: a tap that changes 25 row labels has their lines
    /// ready by the list's layout pass instead of typesetting them there
    /// (about 1 ms of the main thread on the minis). A line not ready by
    /// then is typeset on the main thread as before. Main thread only.
    private func startTypesetting() {
        guard !text.isEmpty else { return }
        let inProgress = APSKLineInProgress(text: text, attributes: lineAttributes)
        lineInProgress = inProgress
        APSKLineTypesetter.typesetInBackground(inProgress)
    }

    /// The attributes a line is typeset with, made once per label: the font,
    /// drawn in the context's fill color (the label color resolved for the
    /// appearance at draw time).
    private lazy var lineAttributes: CFDictionary = {
        let fromContext = kCTForegroundColorFromContextAttributeName as String
        return [kCTFontAttributeName as String: font, fromContext: true] as NSDictionary as CFDictionary
    }()

    private func adopt(_ line: CTLine) {
        typesetCount += 1
        cachedLine = line
    }

    /// Whether the label holds a text not typeset yet (a line finished off
    /// the main thread counts as typeset).
    var needsTypesetting: Bool {
        cachedLine == nil && !text.isEmpty && lineInProgress?.finishedLine == nil
    }

    /// From this many labels on, `typesetTogether` spreads the work over
    /// the cores; fewer are typeset on the main thread when first asked.
    static let concurrentTypesettingMinimum = 4

    /// Typesets *labels*' new texts at once, spread over the cores (a tap
    /// that changes a count in 25 rows typesets 25 lines, about 1.2 ms on
    /// one core of an M4), and adopts the lines. A label whose background
    /// line is still running is typeset again here; the first line adopted
    /// wins, so the cost is only repeated work. Main thread only.
    static func typesetTogether(_ labels: [APSKDrawnLabel]) {
        let waiting = labels.filter(\.needsTypesetting)
        guard waiting.count >= concurrentTypesettingMinimum else { return }
        let lines = APSKLineTypesetter.lines(for: waiting.map { (text: $0.text, attributes: $0.lineAttributes) })
        for (label, line) in zip(waiting, lines) {
            label.adopt(line)
        }
    }

    /// Whether a line for the current text was started off the main
    /// thread (specs).
    var hasALineInProgress: Bool {
        lineInProgress != nil
    }

    /// The line the label draws, if it adopted one (specs).
    var adoptedLine: CTLine? {
        cachedLine
    }

    /// The background line for the current text, once finished (specs).
    var finishedLineInProgress: CTLine? {
        lineInProgress?.finishedLine
    }

    /// The width the text takes on one line, insets included.
    var oneLineWidth: CGFloat {
        if let cachedOneLineWidth { return cachedOneLineWidth }
        let width = ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))) + 2 * Self.sideInset
        cachedOneLineWidth = width
        return width
    }

    /// One line's height, as an `NSTextField` label of this font has.
    var lineHeight: CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }

    /// The label's height at *width*: one line when the text fits (or the
    /// label truncates to one line), else the wrapped text, at most `lineCap`
    /// lines.
    func height(forWidth width: CGFloat) -> CGFloat {
        if lineCap == 1 || oneLineWidth <= width + 0.5 { return lineHeight }
        if let cachedHeight, abs(cachedHeight.width - width) < 0.5 { return cachedHeight.height }
        let bounding = attributedText.boundingRect(
            with: NSSize(width: max(width - 2 * Self.sideInset, 1), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        var height = ceil(bounding.height)
        if lineCap > 1 { height = min(height, lineHeight * CGFloat(lineCap)) }
        height = max(height, lineHeight)
        cachedHeight = (width, height)
        return height
    }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: oneLineWidth, height: lineHeight)
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard !text.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        let inner = bounds.insetBy(dx: Self.sideInset, dy: 0)
        if !strikethrough, oneLineWidth <= bounds.width + 0.5 {
            // The cached line, at its baseline, in the label's color.
            context.saveGState()
            context.textMatrix = .identity
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            context.setFillColor(color.cgColor)
            context.textPosition = oneLineTextPosition(in: bounds.size)
            CTLineDraw(line, context)
            context.restoreGState()
        } else {
            attributedText.draw(with: inner, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        }
    }

    /// The whole label of *size* drawn into a bitmap of its own at *scale*
    /// pixels per point, as `draw(_:)` draws a text that fits on one line;
    /// nil for any other text (empty, struck through, or wider than the
    /// label), which `draw(_:)` handles. *flipped* mirrors the bitmap for a
    /// layer whose contents Core Animation flips (`contentsAreFlipped()`),
    /// so it shows upright.
    func picture(size: CGSize, scale: CGFloat, flipped: Bool) -> CGImage? {
        guard !text.isEmpty, !strikethrough, oneLineWidth <= size.width + 0.5 else { return nil }
        let pixelWidth = Int(ceil(size.width * scale))
        let pixelHeight = Int(ceil(size.height * scale))
        guard pixelWidth > 0, pixelHeight > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        if flipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        // The label's color as this label's appearance resolves it, as
        // AppKit makes that appearance current around `draw(_:)`.
        var fill = color.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { fill = color.cgColor }
        context.setFillColor(fill)
        context.textMatrix = .identity
        context.textPosition = oneLineTextPosition(in: size)
        CTLineDraw(line, context)
        return context.makeImage()
    }

    /// Where the one-line text starts in a label of *size*, measured with
    /// +y up from its bottom edge: the side inset or the alignment's
    /// offset, and the baseline that centers the line.
    private func oneLineTextPosition(in size: CGSize) -> CGPoint {
        let inner = CGRect(origin: .zero, size: size).insetBy(dx: Self.sideInset, dy: 0)
        let textWidth = oneLineWidth - 2 * Self.sideInset
        var x = inner.minX
        switch textAlignment {
        case .center: x = inner.minX + floor((inner.width - textWidth) / 2)
        case .right: x = inner.maxX - textWidth
        default: break
        }
        return CGPoint(x: x, y: size.height - floor((size.height - lineHeight) / 2) - ceil(font.ascender))
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        drawAgain()
    }

    // Accessibility: a static text whose value is the label's text, as an
    // `NSTextField` label reports.
    public override func isAccessibilityElement() -> Bool { true }
    public override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    public override func accessibilityValue() -> Any? { text }
}

/// Typesetting that touches no view: any thread may call it. CoreText
/// lines, attributed strings and fonts are thread-safe; the attribute
/// dictionary is made on the main thread and never changed.
enum APSKLineTypesetter {
    /// Where row labels' new texts are typeset off the main thread.
    static let queue = DispatchQueue(
        label: "asset_pipeline.drawn-label-typesetting", qos: .userInteractive, attributes: .concurrent)

    /// Lines waiting for a background worker, and how many workers are
    /// draining them. Read and written only under `pendingLock`.
    private static let pendingLock = NSLock()
    private static var pending: [APSKLineInProgress] = []
    private static var drainerCount = 0

    /// At most this many workers drain the waiting lines at once, so a
    /// patch that sets 25 labels dispatches a handful of workers instead of
    /// one per label (each dispatch that wakes a worker cost the main thread
    /// about 10 us, m4-mini-01 sample).
    static let maximumDrainerCount = 4

    /// Queues *inProgress* to be typeset on a background worker, starting a
    /// worker when fewer than `maximumDrainerCount` are draining. Any thread.
    static func typesetInBackground(_ inProgress: APSKLineInProgress) {
        pendingLock.lock()
        pending.append(inProgress)
        let startsADrainer = drainerCount < maximumDrainerCount
        if startsADrainer { drainerCount += 1 }
        pendingLock.unlock()
        if startsADrainer { queue.async { drainPending() } }
    }

    /// How many workers are draining now (specs).
    static var activeDrainerCount: Int {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        return drainerCount
    }

    /// Typesets waiting lines until none is left, then stops.
    private static func drainPending() {
        while true {
            pendingLock.lock()
            guard !pending.isEmpty else {
                drainerCount -= 1
                pendingLock.unlock()
                return
            }
            let next = pending.removeFirst()
            pendingLock.unlock()
            next.finish(with: line(for: next.text, with: next.attributes))
        }
    }

    /// *text* typeset on one line.
    static func line(for text: String, with attributes: CFDictionary) -> CTLine {
        let attributed = CFAttributedStringCreate(nil, text as CFString, attributes)!
        return CTLineCreateWithAttributedString(attributed)
    }

    /// Every input typeset at once, spread over the cores; each worker
    /// writes only its own slot.
    static func lines(for inputs: [(text: String, attributes: CFDictionary)]) -> [CTLine] {
        var slots = [CTLine?](repeating: nil, count: inputs.count)
        slots.withUnsafeMutableBufferPointer { buffer in
            guard let first = buffer.baseAddress else { return }
            DispatchQueue.concurrentPerform(iterations: inputs.count) { index in
                (first + index).pointee = line(for: inputs[index].text, with: inputs[index].attributes)
            }
        }
        return slots.map { $0! }
    }
}

/// One text being typeset on a background queue for a drawn label. The
/// worker writes the line once; the main thread reads it. Both go through
/// the lock, and nothing else in it changes after `init`.
final class APSKLineInProgress: @unchecked Sendable {
    let text: String
    let attributes: CFDictionary
    private let lock = NSLock()
    private var line: CTLine?

    init(text: String, attributes: CFDictionary) {
        self.text = text
        self.attributes = attributes
    }

    func finish(with made: CTLine) {
        lock.lock()
        line = made
        lock.unlock()
    }

    /// The line, once the worker finished it.
    var finishedLine: CTLine? {
        lock.lock()
        defer { lock.unlock() }
        return line
    }
}

/// Whether VoiceOver or Switch Control is on, kept current by key-value
/// observation of NSWorkspace (main thread only, like the labels that read it).
final class APSKAssistiveApps {
    static let shared = APSKAssistiveApps(observing: NSWorkspace.shared,
                                          voiceOver: \.isVoiceOverEnabled, switchControl: \.isSwitchControlEnabled)
    private(set) var isListening: Bool
    private var observations: [NSKeyValueObservation] = []

    /// Observes *source*'s two flags (NSWorkspace in the app; a stand-in in
    /// specs). Registers first and takes the starting value from `.initial`
    /// (on the main thread it arrives inside `observe`), so a change between
    /// a first read and the registration cannot be missed.
    init<Source: NSObject>(observing source: Source,
                           voiceOver: KeyPath<Source, Bool>, switchControl: KeyPath<Source, Bool>) {
        isListening = false
        let refresh: (Source) -> Void = { [weak self] source in
            let listening = source[keyPath: voiceOver] || source[keyPath: switchControl]
            if Thread.isMainThread {
                self?.isListening = listening
            } else {
                DispatchQueue.main.async { self?.isListening = listening }
            }
        }
        observations = [
            source.observe(voiceOver, options: [.initial]) { source, _ in refresh(source) },
            source.observe(switchControl, options: [.initial]) { source, _ in refresh(source) },
        ]
    }
}

/// The drawn label's reactive state: `apsk_label_set_text` sets its text.
@objc(APSKDrawnLabelState)
public final class APSKDrawnLabelState: NSObject, APSKTextCarrier {
    public weak var label: APSKDrawnLabel?

    init(label: APSKDrawnLabel) {
        self.label = label
        super.init()
    }

    public func apskSetText(_ text: String) {
        label?.setText(text)
    }
}

/// A list row laid out by frame: children left to right, controls at their
/// own size, labels sharing the width left after them.
@objc(APSKRowLineView)
public final class APSKRowLineView: NSView {
    private let spacing: CGFloat
    /// 0 top, 1 center, 2 bottom: where a child shorter than the row sits.
    private let verticalAlignment: Int
    private let padding: NSEdgeInsets
    /// The size the children were last placed for.
    private var placedSize = NSSize(width: -1, height: -1)
    private var childrenNeedPlacement = true
    /// A child's size may have changed (`childFitChanged`): the list
    /// measures the row again.
    private var needsMeasuring = false
    /// Labels whose text changed since the list last asked; their fit is
    /// checked in the list's layout pass (`apRowSizeMayHaveChanged`).
    private var labelsWithNewText: [APSKDrawnLabel] = []

    init(spacing: CGFloat, verticalAlignment: Int, padding: NSEdgeInsets) {
        self.spacing = spacing
        self.verticalAlignment = verticalAlignment
        self.padding = padding
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        nil
    }

    public override var isFlipped: Bool { true }

    /// A new size places the children again at the next layout.
    public override func setFrameSize(_ newSize: NSSize) {
        let isResized = newSize != frame.size
        super.setFrameSize(newSize)
        if isResized { needsLayout = true }
    }

    public override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        subview.translatesAutoresizingMaskIntoConstraints = true
        subview.autoresizingMask = []
        childFitChanged()
    }

    public override func willRemoveSubview(_ subview: NSView) {
        super.willRemoveSubview(subview)
        childFitChanged()
    }

    /// A child's size may have changed: the children are placed again at
    /// the next layout, and the list measures this row again in its next
    /// layout pass.
    @objc public func childFitChanged() {
        needsMeasuring = true
        childrenNeedPlacement = true
        needsLayout = true
        // The list (APRowListView) measures the row again and places it in
        // its layout pass.
        let fitChanged = Selector(("apRowFitChanged:"))
        if let list = superview, list.responds(to: fitChanged) { list.perform(fitChanged, with: self) }
    }

    /// *label*'s text changed. On screen, in a list, only the list hears of
    /// it: its next layout pass asks `apRowSizeMayHaveChanged`, and a text
    /// that fits the label's slot on one line is only drawn again (the row
    /// lays out nothing). Hidden (a spare) or outside a list, the row is measured as
    /// for any other child change.
    func labelTextChanged(_ label: APSKDrawnLabel) {
        let fitChanged = Selector(("apRowFitChanged:"))
        guard !isHidden, let list = superview, list.responds(to: fitChanged) else {
            childFitChanged()
            return
        }
        if !labelsWithNewText.contains(where: { $0 === label }) { labelsWithNewText.append(label) }
        list.perform(fitChanged, with: self)
    }

    /// Whether the row's size or its children's frames may have changed
    /// since it was placed: a child changed, or a label's new text no
    /// longer fits its slot on one line, or the label had wrapped. The list
    /// calls it in its layout pass, where the new texts are typeset or their
    /// background lines adopted (once: drawing uses the same line). Clears
    /// what it checked.
    @objc public func apRowSizeMayHaveChanged() -> Bool {
        let labels = labelsWithNewText
        labelsWithNewText.removeAll()
        // A placement still pending (measured outside a layout pass, then
        // given new text) compares against nothing placed yet.
        if needsMeasuring || childrenNeedPlacement {
            needsMeasuring = false
            return true
        }
        for label in labels {
            guard label.superview === self, !label.isHidden, label.placedOneLineWidth != nil else { return true }
            // The label's slot only grows while the row is mounted: a text
            // that fits it on one line (narrower ones included: system
            // digits are proportional, so a count changes the width by a
            // point or two every tap) keeps every frame in the row. A wider
            // text, or a label that wrapped before, measures the row.
            if label.oneLineWidth > label.frame.width + 0.5 || abs(label.frame.height - label.lineHeight) > 0.5 { return true }
        }
        return false
    }

    private var shownChildren: [NSView] {
        subviews.filter { !$0.isHidden }
    }

    /// A spacer: a plain view with no size of its own, which takes the
    /// width the row has left (as an NSStackView spacer does).
    /// An empty plain view pinned to a width (a design-sized ZStack) is a
    /// child of that size, not a spacer.
    private func isSpacer(_ child: NSView) -> Bool {
        type(of: child) == NSView.self && child.subviews.isEmpty
            && child.intrinsicContentSize.width == NSView.noIntrinsicMetric
            && !child.constraints.contains { constraint in
                constraint.firstItem === child && constraint.secondItem == nil
                    && constraint.firstAttribute == .width && constraint.relation == .equal && constraint.isActive
            }
    }

    /// How many times a list asked for its rows' new texts (specs; main
    /// thread only).
    private(set) static var typesetRequestCount = 0

    /// Typesets the new texts of every label in *rows* at once, before the
    /// list asks each row whether its size may have changed (the list's
    /// layout pass, APRowListView in the bridge).
    @objc(apTypesetNewTextsInRows:) public static func typesetNewTexts(inRows rows: [NSView]) {
        typesetRequestCount += 1
        var labels: [APSKDrawnLabel] = []
        for case let row as APSKRowLineView in rows {
            labels.append(contentsOf: row.labelsWithNewText)
        }
        APSKDrawnLabel.typesetTogether(labels)
    }

    /// Whether the row is as wide as the list (it holds a spacer).
    var spansList: Bool {
        subviews.contains { !$0.isHidden && isSpacer($0) }
    }

    /// Places the children again at the next layout (a child's size
    /// changed and the row keeps its own size). Asks nothing of the list,
    /// so the list may call it while it measures the row.
    @objc(apRowPlaceChildren) public func placeChildren() {
        childrenNeedPlacement = true
        needsLayout = true
        // The list has just measured the row (or will place it now).
        needsMeasuring = false
        labelsWithNewText.removeAll()
    }

    /// The width the row asks for: its children at their own widths, or
    /// the whole list when it holds a spacer.
    @objc public func apRowNaturalWidth() -> CGFloat {
        let children = shownChildren
        if children.contains(where: isSpacer) { return .greatestFiniteMagnitude }
        var width = padding.left + padding.right + spacing * CGFloat(max(children.count - 1, 0))
        for child in children {
            if let label = child as? APSKDrawnLabel {
                width += label.oneLineWidth
            } else {
                width += ownSize(of: child).width
            }
        }
        return ceil(width)
    }

    /// A control's own size: an exact width or height the view is pinned
    /// to, else its intrinsic size, or its fitting size where it has none.
    private func ownSize(of child: NSView) -> NSSize {
        var size = child.intrinsicContentSize
        var pinnedWidth: CGFloat?
        var heightIsPinned = false
        for constraint in child.constraints
        where constraint.firstItem === child && constraint.secondItem == nil
            && constraint.relation == .equal && constraint.isActive {
            switch constraint.firstAttribute {
            case .width:
                size.width = constraint.constant
                pinnedWidth = constraint.constant
            case .height:
                size.height = constraint.constant
                heightIsPinned = true
            default: break
            }
        }
        // An exact width and an aspect ratio (width divided by height) with
        // no height pin: the ratio gives the height, as
        // `APSKLayout.setAspectRatio` does (a 32-wide image at 16:9 is 18
        // high).
        if let width = pinnedWidth, !heightIsPinned,
           let ratio = APSKLayout.aspectRatio(of: child), ratio > 0 {
            size.height = width / ratio
        }
        if size.width == NSView.noIntrinsicMetric || size.height == NSView.noIntrinsicMetric {
            let fitting = child.fittingSize
            if size.width == NSView.noIntrinsicMetric { size.width = fitting.width }
            if size.height == NSView.noIntrinsicMetric { size.height = fitting.height }
        }
        return size
    }

    /// The children's frames for a row *width* wide, and the row's height.
    private func frames(forWidth width: CGFloat) -> (frames: [NSRect], height: CGFloat) {
        let children = shownChildren
        let inner = max(width - padding.left - padding.right, 0)
        var widths = [CGFloat](repeating: 0, count: children.count)
        var heights = [CGFloat](repeating: 0, count: children.count)
        var labelIndexes: [Int] = []
        var spacerIndexes: [Int] = []
        var used = spacing * CGFloat(max(children.count - 1, 0))
        for (index, child) in children.enumerated() {
            if child is APSKDrawnLabel {
                labelIndexes.append(index)
            } else if isSpacer(child) {
                spacerIndexes.append(index)
            } else {
                let size = ownSize(of: child)
                widths[index] = size.width
                heights[index] = size.height
                used += size.width
            }
        }
        // The labels share what is left, shortest first, each at most its
        // own width (a label wraps in a narrower share), so what a short
        // label leaves goes to the longer ones. With no spacer the last
        // label also takes the rest; spacers split whatever the labels leave.
        var free = max(inner - used, 0)
        let labelWidths = labelIndexes.map { (children[$0] as? APSKDrawnLabel)?.oneLineWidth ?? 0 }
        let shortestFirst = labelIndexes.indices.sorted { labelWidths[$0] < labelWidths[$1] }
        for (position, labelPosition) in shortestFirst.enumerated() {
            let fairShare = floor(free / CGFloat(labelIndexes.count - position))
            let share = min(labelWidths[labelPosition], fairShare)
            widths[labelIndexes[labelPosition]] = share
            free = max(free - share, 0)
        }
        if spacerIndexes.isEmpty, let last = labelIndexes.last {
            widths[last] += free
            free = 0
        }
        for index in labelIndexes {
            guard let label = children[index] as? APSKDrawnLabel else { continue }
            heights[index] = label.height(forWidth: widths[index])
        }
        for (position, index) in spacerIndexes.enumerated() {
            let share = floor(free / CGFloat(spacerIndexes.count - position))
            widths[index] = share
            free = max(free - share, 0)
        }
        let contentHeight = heights.max() ?? 0
        var frames: [NSRect] = []
        var x = padding.left
        for index in children.indices {
            var y = padding.top
            switch verticalAlignment {
            case 1: y += floor((contentHeight - heights[index]) / 2)
            case 2: y += contentHeight - heights[index]
            default: break
            }
            frames.append(NSRect(x: x, y: y, width: widths[index], height: heights[index]))
            x += widths[index] + spacing
        }
        return (frames, contentHeight + padding.top + padding.bottom)
    }

    /// The row's height at *width* (the list measures rows with it).
    @objc public func apRowHeight(forWidth width: CGFloat) -> CGFloat {
        frames(forWidth: width).height
    }

    public override func layout() {
        super.layout()
        guard childrenNeedPlacement || bounds.size != placedSize else { return }
        childrenNeedPlacement = false
        placedSize = bounds.size
        let children = shownChildren
        let placement = frames(forWidth: bounds.width)
        for (index, child) in children.enumerated() {
            if child.frame != placement.frames[index] { child.frame = placement.frames[index] }
            if let label = child as? APSKDrawnLabel { label.placedOneLineWidth = label.oneLineWidth }
        }
    }

    /// Inserts *child* as the row's child at *index* (a patch added or moved
    /// it).
    func insertChild(_ child: NSView, at index: Int) {
        let others = subviews.filter { $0 !== child }
        if index < others.count {
            if child.superview === self {
                // Moving within the row keeps the view in the window.
                child.removeFromSuperview()
            }
            addSubview(child, positioned: .below, relativeTo: others[index])
        } else {
            if child.superview === self { child.removeFromSuperview() }
            addSubview(child)
        }
    }
}

/// How many times a list asked its row lines to typeset new texts (specs).
@_cdecl("apsk_row_line_typeset_request_count")
public func apskRowLineTypesetRequestCount() -> Int {
    APSKRowLineView.typesetRequestCount
}

/// A +1 row line for a list row.
@_cdecl("apsk_make_row_line")
public func apskMakeRowLine(
    _ spacing: Double, _ verticalAlignment: Int32,
    _ top: Double, _ leading: Double, _ bottom: Double, _ trailing: Double
) -> UnsafeMutableRawPointer {
    let row = APSKRowLineView(spacing: CGFloat(spacing), verticalAlignment: Int(verticalAlignment),
                              padding: NSEdgeInsets(top: top, left: leading, bottom: bottom, right: trailing))
    return Unmanaged.passRetained(row).toOpaque()
}

/// 1 when *view* is a row line.
@_cdecl("apsk_view_is_row_line")
public func apskViewIsRowLine(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue() is APSKRowLineView ? 1 : 0
}

/// Puts *child* into the row line *row* at *index* (moving it when it is
/// there already).
@_cdecl("apsk_row_line_insert_child")
public func apskRowLineInsertChild(_ rowPointer: UnsafeMutableRawPointer, _ childPointer: UnsafeMutableRawPointer, _ index: Int) {
    let row = Unmanaged<APSKRowLineView>.fromOpaque(rowPointer).takeUnretainedValue()
    let child = Unmanaged<NSView>.fromOpaque(childPointer).takeUnretainedValue()
    row.insertChild(child, at: index)
}

/// Builds a label inside a row line: a drawn label when the label is plain
/// read-only text the AppKit label supports, else what
/// `apsk_make_appkit_label` builds. Same ownership as that function.
@_cdecl("apsk_make_row_line_label")
public func apskMakeRowLineLabel(
    _ cText: UnsafePointer<CChar>?,
    _ overridesPointer: UnsafeMutableRawPointer,
    _ outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> UnsafeMutableRawPointer {
    let overrides = Unmanaged<LabelOverrides>.fromOpaque(overridesPointer).takeUnretainedValue()
    guard APSKAppKitLabel.supports(overrides), overrides.hidden?.boolValue != true else {
        return apskMakeAppKitLabel(cText, overridesPointer, outState)
    }
    let text = cText.map { String(cString: $0) } ?? ""
    let label = APSKAppKitLabel.makeDrawn(overrides: overrides)
    label.setText(text)
    let state = APSKDrawnLabelState(label: label)
    outState?.pointee = Unmanaged.passRetained(state).toOpaque()
    return Unmanaged.passRetained(label).toOpaque()
}
#endif
