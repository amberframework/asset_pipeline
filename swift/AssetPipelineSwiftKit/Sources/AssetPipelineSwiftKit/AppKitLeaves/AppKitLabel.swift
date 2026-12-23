// AppKitLabel — `UI::Label` as a plain AppKit `NSTextField` label on macOS
// (phase 3 of the view-layer plan).
//
// A hosted SwiftUI `Text` costs about 1.3 ms of main thread to mount and
// 0.2 to 0.3 ms to change; an `NSTextField` label costs about 0.15 ms to
// mount and lays out in AppKit's own pass (phase2-evidence/BACKING.md,
// phase3-evidence/CONTROL_COST.md). Labels are a third of the controls
// on a typical screen and the ones a tap changes most often.
//
// The AppKit label covers what a label's overrides can ask for in AppKit
// terms: font size and weight, the semantic label colors or an explicit
// color, alignment, a line cap, strikethrough, opacity, hidden, and the
// accessibility identifier and label. A label that asks for a background,
// padding, a border, a shadow, a corner radius or a frame keeps the
// SwiftUI facade (`apskAppKitLabelSupports` decides), so its look stays
// what SwiftUI's modifiers draw.
//
// The state object (`APSKAppKitLabelState`) answers the same
// `apsk_label_set_text` the SwiftUI label state does, so Crystal's
// `UI::Label#text=` and the phase 2 patch work for both backings.

#if os(macOS)
import AppKit
import Foundation

/// The AppKit label's reactive state: holds the text field weakly (the
/// view tree owns it) and the attributes a text change must keep.
@objc(APSKAppKitLabelState)
public final class APSKAppKitLabelState: NSObject, APSKTextCarrier {
    public weak var field: NSTextField?
    let strikethrough: Bool
    /// Points of kerning after every character (`UI::Label#tracking`).
    let tracking: CGFloat
    /// Baseline-to-baseline points (`UI::Label#line_height`), nil for the
    /// font's natural pitch.
    let lineHeight: CGFloat?

    init(field: NSTextField, strikethrough: Bool, tracking: CGFloat = 0, lineHeight: CGFloat? = nil) {
        self.field = field
        self.strikethrough = strikethrough
        self.tracking = tracking
        self.lineHeight = lineHeight
        super.init()
    }

    /// The line spacing that brings *font*'s natural line height up to
    /// *lineHeight*; a line height at or below the natural one adds none.
    static func lineSpacing(for lineHeight: CGFloat, font: NSFont) -> CGFloat {
        let natural = font.ascender - font.descender + font.leading
        return max(0, lineHeight - natural)
    }

    public func apskSetText(_ text: String) {
        guard let field else { return }
        if strikethrough || tracking != 0 || lineHeight != nil {
            // An attributed string replaces the field's own alignment and
            // line breaking, so the paragraph style carries them.
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = field.alignment
            paragraph.lineBreakMode = field.lineBreakMode
            let font = field.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            if let lineHeight { paragraph.lineSpacing = Self.lineSpacing(for: lineHeight, font: font) }
            var attributes: [NSAttributedString.Key: Any] = [
                .paragraphStyle: paragraph,
                .font: font,
                .foregroundColor: field.textColor ?? NSColor.labelColor,
            ]
            if strikethrough { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if tracking != 0 { attributes[.kern] = tracking }
            field.attributedStringValue = NSAttributedString(string: text, attributes: attributes)
        } else if field.stringValue != text {
            field.stringValue = text
        }
    }
}

/// A label that wraps. Its intrinsic width is always its text on one line,
/// so it takes the room its row has, as a one-line label does; its intrinsic
/// height is the text wrapped at the width layout gave it. When that width
/// changes (a narrower column, a wider window, new text), the label asks for
/// one more pass with the new height. Nothing is pinned, so no earlier width
/// can hold the text narrow. (AppKit's own wrapping label reports no
/// intrinsic width, so a row that does not pin its width squeezes it away.)
final class APSKWrappingLabelField: NSTextField {
    /// Priorities, all below a control's compression resistance (750), so a
    /// button or switch beside the label keeps its size: the longest word,
    /// then an even share of the row, then the label's own text width.
    static let wordPriority = NSLayoutConstraint.Priority(749.6)
    static let sharePriority = NSLayoutConstraint.Priority(749.5)
    static let compressionPriority = NSLayoutConstraint.Priority(749)
    /// A word wider than this wraps inside itself, as AppKit wraps any
    /// token wider than the line.
    static let longestWordCap: CGFloat = 120
    /// One cell measures words for every wrapping label (main thread only).
    private static let wordCell = NSTextFieldCell(textCell: "")

    /// The width the current intrinsic height was measured at.
    private var measuredWidth: CGFloat = 0
    /// New text since the last layout: its height is measured once layout
    /// has given it a width, not at the old text's width.
    private var textChangedSinceLayout = false
    private var oneLineWidth: CGFloat = 0
    private var wordMinimum: NSLayoutConstraint?
    private var shareMinimum: NSLayoutConstraint?

    override var stringValue: String {
        didSet { textDidChange() }
    }

    override var attributedStringValue: NSAttributedString {
        didSet { textDidChange() }
    }

    private var unbounded: NSRect {
        NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    override var font: NSFont? {
        didSet { textDidChange() }
    }

    /// The cell's size on one line, measured once per text and font
    /// (typesetting is most of a label's cost), with the text and font it
    /// was measured for, so text arriving any other way is measured afresh.
    private var oneLineCellSize: NSSize?
    private var oneLineCellKey: (text: NSAttributedString, font: NSFont?)?
    /// The text needs measuring before the next layout.
    private var textNeedsMeasuring = false

    /// How many times this label has typeset its text on one line (specs).
    private(set) var textMeasurements = 0

    private func measuredOneLine() -> NSSize {
        let text = attributedStringValue
        if let oneLineCellSize, let key = oneLineCellKey, key.font == font, key.text.isEqual(to: text) {
            return oneLineCellSize
        }
        textMeasurements += 1
        let size = cell?.cellSize(forBounds: unbounded) ?? .zero
        oneLineCellSize = size
        oneLineCellKey = (text, font)
        return size
    }

    /// New text only marks the label: it is measured in the constraint pass
    /// before the next layout (`updateConstraints`), once however many times
    /// the text changes before then, so setting text does no typesetting.
    private func textDidChange() {
        oneLineCellSize = nil
        textNeedsMeasuring = true
        needsUpdateConstraints = true
        invalidateIntrinsicContentSize()
    }

    override func updateConstraints() {
        if textNeedsMeasuring { measureText() }
        super.updateConstraints()
    }

    private func measureText() {
        textNeedsMeasuring = false
        let insets = alignmentRectInsets
        let newWidth = measuredOneLine().width - insets.left - insets.right
        // Only text that may wrap at the current width needs a fresh height.
        if newWidth > bounds.width - insets.left - insets.right - 0.5 || measuredWidth < oneLineWidth { textChangedSinceLayout = true }
        oneLineWidth = newWidth
        updateWordMinimum()
    }

    /// In alignment-rect terms, as Auto Layout reads it: the cell's size less
    /// the field's alignment insets (AppKit adds them back to the frame). The
    /// cell honors `maximumNumberOfLines` itself.
    override var intrinsicContentSize: NSSize {
        guard let cell else { return super.intrinsicContentSize }
        let insets = alignmentRectInsets
        let oneLine = measuredOneLine()
        let width = bounds.width
        var size = oneLine
        // New text not yet measured is answered on one line, as AppKit does,
        // until layout gives it a width.
        if !textChangedSinceLayout, !textNeedsMeasuring, width > 0, width < oneLine.width - 0.5 {
            size.height = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: CGFloat.greatestFiniteMagnitude)).height
        }
        return NSSize(width: ceil(oneLine.width - insets.left - insets.right), height: ceil(size.height - insets.top - insets.bottom))
    }

    override func layout() {
        super.layout()
        updateShareMinimum()
        if textChangedSinceLayout || abs(bounds.width - measuredWidth) > 0.5 {
            textChangedSinceLayout = false
            measuredWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }

    /// The longest word (split at whitespace, so punctuation stays with its
    /// word), capped: a URL or text without spaces is one long token, which
    /// the cap lets wrap inside itself. Text no wider than the cap on one
    /// line is its own minimum, with no word pass.
    private func updateWordMinimum() {
        let insets = alignmentRectInsets
        var width = oneLineWidth
        if oneLineWidth > Self.longestWordCap {
            let cell = Self.wordCell
            cell.font = font
            var longest: CGFloat = 0
            for word in stringValue.split(whereSeparator: { $0.isWhitespace }) {
                cell.stringValue = String(word)
                longest = max(longest, cell.cellSize(forBounds: unbounded).width - insets.left - insets.right)
                if longest >= Self.longestWordCap { break }
            }
            width = min(longest, Self.longestWordCap)
        }
        width = max(ceil(width), 0)
        if let wordMinimum {
            if abs(wordMinimum.constant - width) > 0.5 { wordMinimum.constant = width }
        } else {
            let constraint = widthAnchor.constraint(greaterThanOrEqualToConstant: width)
            constraint.priority = Self.wordPriority
            constraint.isActive = true
            wordMinimum = constraint
        }
    }

    /// The horizontal stack this label is laid out in (itself or an
    /// enclosing view being one of the stack's arranged views), and that
    /// arranged view.
    static func enclosingRow(of view: NSView) -> (NSStackView, NSView)? {
        var child: NSView = view
        while let parent = child.superview {
            if let stack = parent as? NSStackView, stack.orientation == .horizontal, stack.arrangedSubviews.contains(child) {
                return (stack, child)
            }
            if let stack = parent as? NSStackView, stack.orientation == .vertical { return nil }
            child = parent
        }
        return nil
    }

    /// What the share was last computed from; layout returns early while it
    /// holds.
    private var shareInputs: (rowWidth: CGFloat, count: Int, oneLine: CGFloat) = (-1, -1, -1)

    /// Whether a view is a text label (a wrapping label, a one-line label,
    /// or a wrapper around one).
    static func label(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, !field.isEditable, !field.isBezeled { return field }
        if view.subviews.count == 1, let field = view.subviews.first as? NSTextField, !field.isEditable, !field.isBezeled { return field }
        return nil
    }

    /// A one-line label in the row changed its text, or left the row: the
    /// share is computed again at the next layout.
    func invalidateShare() {
        shareInputs = (-1, -1, -1)
        needsLayout = true
    }

    /// Asks every wrapping label in *row* to compute its share again.
    static func invalidateShares(in row: NSStackView) {
        objc_setAssociatedObject(row, &freeWidthKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        for view in row.arrangedSubviews {
            (label(in: view) as? APSKWrappingLabelField)?.invalidateShare()
        }
    }

    /// The width a row's controls and spacing leave for its labels, at one
    /// row width and view count.
    private final class RowFreeWidth {
        let rowWidth: CGFloat
        let viewCount: Int
        let free: CGFloat

        init(rowWidth: CGFloat, viewCount: Int, free: CGFloat) {
            self.rowWidth = rowWidth
            self.viewCount = viewCount
            self.free = free
        }
    }

    private static var freeWidthKey: UInt8 = 0

    /// The width *row*'s controls and spacing leave for its labels, measured
    /// once per main-queue turn however many wrapping labels the row holds:
    /// each needs it for its share, and a control's fitting size lays the
    /// control out in a layout engine of its own (a SwiftUI-hosted button
    /// measures through its bezel). The measurement is dropped on the next
    /// turn, when the row's width or view count changes, or when a label asks
    /// the row for new shares.
    private static func freeWidth(of row: NSStackView, visible: [NSView], controls: [NSView]) -> CGFloat {
        if let measured = objc_getAssociatedObject(row, &freeWidthKey) as? RowFreeWidth,
           measured.rowWidth == row.bounds.width, measured.viewCount == visible.count {
            return measured.free
        }
        let spacing = row.spacing * CGFloat(max(visible.count - 1, 0))
        let free = row.bounds.width - spacing - controls.reduce(0) { $0 + fittingWidth(of: $1) }
        let measured = RowFreeWidth(rowWidth: row.bounds.width, viewCount: visible.count, free: free)
        objc_setAssociatedObject(row, &freeWidthKey, measured, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        DispatchQueue.main.async { [weak row] in
            guard let row, objc_getAssociatedObject(row, &freeWidthKey) as? RowFreeWidth === measured else { return }
            objc_setAssociatedObject(row, &freeWidthKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        return free
    }

    /// The width *control* takes in its row: the constant it pins its width
    /// to at priority 999 or above (the renderer's pin for a sized view, such
    /// as a 32-wide image), which wins over its content size; otherwise its
    /// fitting size. A pinned control skips the layout engine that
    /// `fittingSize` builds for it, once per row on every change of a label
    /// in the row. Only a constraint someone added counts: AppKit's own
    /// content-size constraints (a subclass) also read as equal, priority
    /// 1000 width pins, but they stand for the hugging and compression
    /// priorities, so a control with only those is measured. A control that
    /// keeps its fitting width (`APSKFittingWidthCaching`) is measured once
    /// per change it reports, not once per row turn.
    static func fittingWidth(of control: NSView) -> CGFloat {
        let constraints = control.constraints
        let widthPin = constraints.first { pin in
            type(of: pin) == NSLayoutConstraint.self
                && pin.isActive && pin.firstItem === control && pin.secondItem == nil && pin.firstAttribute == .width
                && pin.relation == .equal && pin.priority.rawValue >= 999
        }
        if let widthPin { return widthPin.constant }
        if let caching = control as? APSKFittingWidthCaching {
            return caching.fittingWidthCache.width(of: control, constraints: constraints)
        }
        return control.fittingSize.width
    }

    static let oneLineShareIdentifier = "apsk.one-line-share"

    /// A one-line label in the row gets the same share, so it truncates to
    /// its part of the row instead of giving all of it away.
    private static func shareOneLineLabel(_ field: NSTextField, share: CGFloat) {
        let width = min(field.intrinsicContentSize.width, share)
        if let existing = field.constraints.first(where: { $0.identifier == oneLineShareIdentifier }) {
            if abs(existing.constant - width) > 0.5 { existing.constant = width }
            return
        }
        let constraint = field.widthAnchor.constraint(greaterThanOrEqualToConstant: width)
        constraint.priority = sharePriority
        constraint.identifier = oneLineShareIdentifier
        constraint.isActive = true
    }

    /// An even share of the row's free width (after its controls) for each
    /// text label in it, never more than this label's own text width, so
    /// short labels keep their size and long ones split the row. One-line
    /// labels in the row truncate before any wrapping label gives up its
    /// share (700), and among wrapping labels the later one gives way first,
    /// so the row has one answer.
    private func updateShareMinimum() {
        guard let (row, _) = Self.enclosingRow(of: self) else {
            shareMinimum?.isActive = false
            shareInputs = (-1, -1, -1)
            return
        }
        let inputs = (rowWidth: row.bounds.width, count: row.arrangedSubviews.count, oneLine: oneLineWidth)
        if inputs == shareInputs { return }
        shareInputs = inputs
        let visible = row.arrangedSubviews.filter { !$0.isHidden }
        let labels = visible.filter { Self.label(in: $0) != nil }
        let controls = visible.filter { Self.label(in: $0) == nil }
        let free = Self.freeWidth(of: row, visible: visible, controls: controls)
        let share = max(floor(free / CGFloat(max(labels.count, 1))), 0)
        let width = min(oneLineWidth, share)
        if let shareMinimum {
            if abs(shareMinimum.constant - width) > 0.5 { shareMinimum.constant = width }
            shareMinimum.isActive = true
        } else {
            let constraint = widthAnchor.constraint(greaterThanOrEqualToConstant: width)
            constraint.priority = Self.sharePriority
            constraint.isActive = true
            shareMinimum = constraint
        }
        var wrappingPosition = 0
        for view in labels {
            guard let field = Self.label(in: view) else { continue }
            let priority: NSLayoutConstraint.Priority
            if field is APSKWrappingLabelField {
                priority = NSLayoutConstraint.Priority(Float(749 - min(wrappingPosition, 40)))
                wrappingPosition += 1
            } else {
                priority = NSLayoutConstraint.Priority(700)
                Self.shareOneLineLabel(field, share: share)
            }
            if field.contentCompressionResistancePriority(for: .horizontal) != priority {
                field.setContentCompressionResistancePriority(priority, for: .horizontal)
            }
        }
    }
}

/// A control that keeps the fitting width a row measures it at
/// (`APSKWrappingLabelField.fittingWidth(of:)`). Its fitting size comes
/// from its intrinsic size and the constraints on it alone (its parts are
/// laid out by frame), so the control drops the kept width whenever its
/// intrinsic size is invalidated or a part that sets it (title, font,
/// control size) changes. Every wrapping label in its row then reads the
/// same width as before, without a layout engine of its own per turn.
protocol APSKFittingWidthCaching: NSView {
    var fittingWidthCache: APSKFittingWidthCache { get }
}

/// A control's fitting width, kept until the control drops it, its own
/// constraints change, or it moves to a screen of another scale (main
/// thread only).
final class APSKFittingWidthCache {
    private var width: CGFloat?
    /// The constraints someone added to the control, with the constant and
    /// priority they had when it was measured. AppKit's own content-size
    /// and autoresizing constraints are left out: they follow the intrinsic
    /// size and the parts' frames, which the control reports itself.
    private var measuredConstraints: [(constraint: NSLayoutConstraint, constant: CGFloat, priority: Float)] = []
    private var measuredScale: CGFloat = 0
    /// How many times the control has been measured (specs).
    private(set) var measurements = 0

    /// The control's intrinsic size or a part that sets it changed.
    func drop() { width = nil }

    func width(of control: NSView, constraints: [NSLayoutConstraint]) -> CGFloat {
        let added = constraints.filter { type(of: $0) == NSLayoutConstraint.self }
        let scale = control.window?.backingScaleFactor ?? 0
        if let width, scale == measuredScale, added.count == measuredConstraints.count,
           zip(added, measuredConstraints).allSatisfy({ $0 === $1.constraint && $0.constant == $1.constant && $0.priority.rawValue == $1.priority }) {
            return width
        }
        measurements += 1
        let measured = control.fittingSize.width
        width = measured
        measuredScale = scale
        measuredConstraints = added.map { ($0, $0.constant, $0.priority.rawValue) }
        return measured
    }
}

/// A one-line label. Its share of a row is set by the wrapping labels in that
/// row (`APSKWrappingLabelField.updateShareMinimum`), so new text asks them to
/// compute the share again, and leaving the row drops the share.
final class APSKOneLineLabelField: NSTextField {
    override var stringValue: String {
        didSet { textDidChange() }
    }

    override var attributedStringValue: NSAttributedString {
        didSet { textDidChange() }
    }

    private func textDidChange() {
        guard let row = APSKWrappingLabelField.enclosingRow(of: self)?.0 else { return }
        APSKWrappingLabelField.invalidateShares(in: row)
    }

    /// Moving drops the share; the wrapping labels of a new row set it again
    /// at their next layout, and those of the row it left take the room back
    /// (its view count is part of their share's inputs). On screen the row
    /// being left is also told directly. Off screen it may be deallocating,
    /// and the new superview may still be initializing (`NSStackView(views:)`),
    /// so neither is asked about its views.
    override func viewWillMove(toSuperview newSuperview: NSView?) {
        if newSuperview !== superview, window != nil, let row = APSKWrappingLabelField.enclosingRow(of: self)?.0 {
            APSKWrappingLabelField.invalidateShares(in: row)
        }
        super.viewWillMove(toSuperview: newSuperview)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if let share = constraints.first(where: { $0.identifier == APSKWrappingLabelField.oneLineShareIdentifier }) {
            removeConstraint(share)
        }
    }
}

enum APSKAppKitLabel {
    /// Whether the AppKit label draws everything *overrides* asks for.
    /// The rest stays on the SwiftUI facade.
    static func supports(_ overrides: LabelOverrides) -> Bool {
        overrides.backgroundColor == nil
            && overrides.cornerRadius == nil
            && overrides.paddingTop == nil && overrides.paddingLeading == nil
            && overrides.paddingBottom == nil && overrides.paddingTrailing == nil
            && overrides.borderWidth == nil && overrides.borderColor == nil
            && overrides.shadowRadius == nil && overrides.shadowColor == nil
            && overrides.shadowOffsetX == nil && overrides.shadowOffsetY == nil
            && overrides.minWidth == nil && overrides.minHeight == nil
            && overrides.maxWidth == nil && overrides.maxHeight == nil
            // A trailing link is a link run inside the SwiftUI text.
            && !APSKLabelHost.hasTrailingLink(overrides)
    }

    static func make(text: String, overrides: LabelOverrides) -> (NSTextField, APSKAppKitLabelState) {
        // A line cap of one keeps the label on one line and truncates the
        // tail; otherwise it wraps where its width runs out, like `Text`.
        let lineCap = overrides.numberOfLines?.intValue ?? 0
        let field: NSTextField = lineCap == 1 ? APSKOneLineLabelField(labelWithString: "") : APSKWrappingLabelField(labelWithString: "")
        // Labels give way before the controls beside them in a row (750): a
        // one-line label truncates, a wrapping label wraps down to its share
        // of the row and its longest word (APSKWrappingLabelField).
        field.setContentCompressionResistancePriority(APSKWrappingLabelField.compressionPriority, for: .horizontal)
        field.translatesAutoresizingMaskIntoConstraints = false
        // SwiftUI's `Text` on macOS: the body font (13 pt) unless the
        // label sets a size; the weight alone keeps the body size.
        let size = overrides.fontSize.map { CGFloat($0.doubleValue) } ?? NSFont.systemFontSize
        field.font = nativeFont(overrides, size: size)
        field.textColor = textColor(overrides)
        switch overrides.textAlignment {
        case "center": field.alignment = .center
        case "trailing": field.alignment = .right
        default: field.alignment = .natural
        }
        if lineCap == 1 {
            field.lineBreakMode = .byTruncatingTail
            field.maximumNumberOfLines = 1
        } else {
            field.lineBreakMode = .byWordWrapping
            field.maximumNumberOfLines = lineCap
            field.cell?.wraps = true
            field.cell?.truncatesLastVisibleLine = true
        }
        if let opacity = overrides.opacity { field.alphaValue = CGFloat(opacity.doubleValue) }
        // SwiftUI's `.hidden()` keeps the label's space in its stack; a
        // hidden `NSView` would leave its `NSStackView` instead.
        if let hidden = overrides.hidden, hidden.boolValue {
            field.alphaValue = 0
            field.setAccessibilityElement(false)
        }
        if let identifier = overrides.accessibilityIdentifier { field.setAccessibilityIdentifier(identifier) }
        if let name = overrides.apskAccessibilityLabel { field.setAccessibilityLabel(name) }
        let state = APSKAppKitLabelState(field: field, strikethrough: overrides.strikethrough?.boolValue ?? false,
                                         tracking: CGFloat(overrides.tracking?.doubleValue ?? 0),
                                         lineHeight: overrides.lineHeight.map { CGFloat($0.doubleValue) })
        state.apskSetText(text)
        return (field, state)
    }

    /// A drawn label (list rows, AppKitRowLine.swift) with the font, color,
    /// alignment, line cap, strikethrough, opacity and accessibility names
    /// *overrides* asks for, as `make` gives an `NSTextField` label.
    static func makeDrawn(overrides: LabelOverrides) -> APSKDrawnLabel {
        let size = overrides.fontSize.map { CGFloat($0.doubleValue) } ?? NSFont.systemFontSize
        let alignment: NSTextAlignment
        switch overrides.textAlignment {
        case "center": alignment = .center
        case "trailing": alignment = .right
        default: alignment = .natural
        }
        let label = APSKDrawnLabel(
            font: nativeFont(overrides, size: size),
            color: textColor(overrides),
            alignment: alignment,
            lineCap: overrides.numberOfLines?.intValue ?? 0,
            strikethrough: overrides.strikethrough?.boolValue ?? false)
        if let opacity = overrides.opacity { label.alphaValue = CGFloat(opacity.doubleValue) }
        if let identifier = overrides.accessibilityIdentifier { label.setAccessibilityIdentifier(identifier) }
        if let name = overrides.apskAccessibilityLabel { label.setAccessibilityLabel(name) }
        return label
    }
    
    private static func nativeFont(_ overrides: LabelOverrides, size: CGFloat) -> NSFont {
        let weight = fontWeight(overrides.fontWeight)
        if let theme = NativeTheme.current {
            let face = (overrides.displayFont?.boolValue ?? false) ? theme.displayFace : theme.interfaceFace
            let points = overrides.fontSize == nil ? ((overrides.displayFont?.boolValue ?? false) ? theme.displaySize : theme.bodySize) : size
            let descriptor = NSFontDescriptor(fontAttributes: [.family: face, .traits: [NSFontDescriptor.TraitKey.weight: weight]])
            if let font = NSFont(descriptor: descriptor, size: points) { return font }
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }

    /// The semantic role colors track the appearance; an explicit color
    /// wins over a role, as in the SwiftUI facade.
    private static func textColor(_ overrides: LabelOverrides) -> NSColor {
        if let color = overrides.foregroundColor { return color }
        if let theme = NativeTheme.current { return theme.text(overrides.labelRole) }
        switch overrides.labelRole {
        case "secondary": return .secondaryLabelColor
        case "tertiary": return .tertiaryLabelColor
        case "quaternary": return .quaternaryLabelColor
        default: return .labelColor
        }
    }

    /// The SwiftUI `Font.Weight` raw values the populator sends
    /// (ultraLight -3 ... black 5).
    static func fontWeight(_ rawValue: NSNumber?) -> NSFont.Weight {
        switch rawValue?.intValue ?? 0 {
        case -3: return .ultraLight
        case -2: return .thin
        case -1: return .light
        case 1: return .medium
        case 2: return .semibold
        case 3: return .bold
        case 4: return .heavy
        case 5: return .black
        default: return .regular
        }
    }
}

/// Builds a `UI::Label`: an AppKit `NSTextField` label when the AppKit
/// label draws every override the label sets, else the SwiftUI facade.
/// Writes a +1 retained state pointer through `outState` (released by
/// `apsk_state_release`) and returns a +1 retained view (the Crystal
/// handle releases it).
@_cdecl("apsk_make_appkit_label")
public func apskMakeAppKitLabel(
    _ cText: UnsafePointer<CChar>?,
    _ overridesPointer: UnsafeMutableRawPointer,
    _ outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> UnsafeMutableRawPointer {
    let text = cText.map { String(cString: $0) } ?? ""
    let overrides = Unmanaged<LabelOverrides>.fromOpaque(overridesPointer).takeUnretainedValue()
    guard APSKAppKitLabel.supports(overrides) else {
        let hosted = LabelFacade.makeReactiveLabel(text: text, overrides: overrides, outState: outState)
        return Unmanaged.passRetained(hosted).toOpaque()
    }
    let (field, state) = APSKAppKitLabel.make(text: text, overrides: overrides)
    outState?.pointee = Unmanaged.passRetained(state).toOpaque()
    return Unmanaged.passRetained(field).toOpaque()
}

/// Whether the view is one of the plain AppKit leaf controls (1) rather
/// than a SwiftUI facade (0). The patch and the specs use it.
@_cdecl("apsk_view_is_appkit_leaf")
public func apskViewIsAppKitLeaf(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    return (view is NSTextField || view is APSKDrawnLabel || view is APSKAppKitButtonView || view is APSKAppKitToggleView) ? 1 : 0
}
#endif
