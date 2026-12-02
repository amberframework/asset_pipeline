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
// that draws its text itself. It typesets a text once (a cached `CTLine`)
// and keeps one backing store (`.onSetNeedsDisplay`); it has no constraint
// (R1). A new text that keeps its size in its slot is only marked for
// display; one that changes it asks the list to measure the row again (at the
// end of a patch, or in the row's layout outside one) or, in a row as wide as
// the list, the row to place its children again.
// `NSTextField` stays for every other label.

#if os(macOS)
import AppKit
import CoreText
import Foundation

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
    private var cachedOneLineWidth: CGFloat?
    /// The height measured for a width, cached per text.
    private var cachedHeight: (width: CGFloat, height: CGFloat)?

    /// How many times this label typeset a text (specs).
    private(set) var typesetCount = 0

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
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        nil
    }

    public override var isFlipped: Bool { true }

    /// The text the label shows (the same name an `NSTextField` uses).
    @objc public var stringValue: String {
        text
    }

    /// Sets new text. A text that keeps the label's size in its slot is
    /// only drawn again: nothing is laid out. In a row at its children's own
    /// width (no spacer) that is the same one-line width, still on one line;
    /// any other text asks the list to measure the row again (at the end of
    /// a patch), without working out a wrapped height first. In a row as
    /// wide as the list, a text that keeps the same one-line width, or a
    /// fixed slot it still fits at the same height, is only drawn again; one
    /// that changes it asks the row to place its children again.
    func setText(_ newText: String) {
        guard newText != text else { return }
        let row = superview as? APSKRowLineView
        if let row, !row.spansList {
            let oneLineBefore = cachedOneLineWidth
            replaceText(with: newText)
            let keepsItsSlot = oneLineBefore == oneLineWidth && oneLineWidth <= bounds.width + 0.5
            if !keepsItsSlot { row.childFitChanged() }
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
        cachedOneLineWidth = nil
        cachedHeight = nil
        needsDisplay = true
    }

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
        typesetCount += 1
        // Drawn in the context's fill color, the label color resolved for the
        // appearance at draw time.
        let fromContext = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
        let plain = NSAttributedString(string: text, attributes: [.font: font, fromContext: true])
        let made = CTLineCreateWithAttributedString(plain)
        cachedLine = made
        return made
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
            let textWidth = oneLineWidth - 2 * Self.sideInset
            var x = inner.minX
            switch textAlignment {
            case .center: x = inner.minX + floor((inner.width - textWidth) / 2)
            case .right: x = inner.maxX - textWidth
            default: break
            }
            context.saveGState()
            context.textMatrix = .identity
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            context.setFillColor(color.cgColor)
            let baseline = bounds.height - floor((bounds.height - lineHeight) / 2) - ceil(font.ascender)
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line, context)
            context.restoreGState()
        } else {
            attributedText.draw(with: inner, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        }
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // Accessibility: a static text whose value is the label's text, as an
    // `NSTextField` label reports.
    public override func isAccessibilityElement() -> Bool { true }
    public override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    public override func accessibilityValue() -> Any? { text }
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
        childrenNeedPlacement = true
        needsLayout = true
        // The list (APRowListView) measures the row again and places it in
        // the row's layout pass.
        let fitChanged = Selector(("apRowFitChanged:"))
        if let list = superview, list.responds(to: fitChanged) { list.perform(fitChanged, with: self) }
    }

    private var shownChildren: [NSView] {
        subviews.filter { !$0.isHidden }
    }

    /// A spacer: a plain view with no size of its own, which takes the
    /// width the row has left (as an NSStackView spacer does).
    private func isSpacer(_ child: NSView) -> Bool {
        type(of: child) == NSView.self && child.subviews.isEmpty
            && child.intrinsicContentSize.width == NSView.noIntrinsicMetric
    }

    /// Whether the row is as wide as the list (it holds a spacer).
    var spansList: Bool {
        shownChildren.contains(where: isSpacer)
    }

    /// Places the children again at the next layout (a child's size
    /// changed and the row keeps its own size). Asks nothing of the list,
    /// so the list may call it while it measures the row.
    @objc(apRowPlaceChildren) public func placeChildren() {
        childrenNeedPlacement = true
        needsLayout = true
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
        for constraint in child.constraints
        where constraint.firstItem === child && constraint.secondItem == nil
            && constraint.relation == .equal && constraint.isActive {
            switch constraint.firstAttribute {
            case .width: size.width = constraint.constant
            case .height: size.height = constraint.constant
            default: break
            }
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
        // The list (APRowListView) measures the row lines a patch changed,
        // this one among them, and places the rows before the children are
        // placed at the row's new size.
        let measureWaiting = Selector(("measureWaitingRowLines"))
        if let list = superview, list.responds(to: measureWaiting) { list.perform(measureWaiting) }
        guard childrenNeedPlacement || bounds.size != placedSize else { return }
        childrenNeedPlacement = false
        placedSize = bounds.size
        let children = shownChildren
        let placement = frames(forWidth: bounds.width)
        for (index, child) in children.enumerated() where child.frame != placement.frames[index] {
            child.frame = placement.frames[index]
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
