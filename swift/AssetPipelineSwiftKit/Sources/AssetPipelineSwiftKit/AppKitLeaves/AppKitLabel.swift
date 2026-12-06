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

    init(field: NSTextField, strikethrough: Bool) {
        self.field = field
        self.strikethrough = strikethrough
        super.init()
    }

    public func apskSetText(_ text: String) {
        guard let field else { return }
        if strikethrough {
            // An attributed string replaces the field's own alignment and
            // line breaking, so the paragraph style carries them.
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = field.alignment
            paragraph.lineBreakMode = field.lineBreakMode
            let attributes: [NSAttributedString.Key: Any] = [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .paragraphStyle: paragraph,
                .font: field.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
                .foregroundColor: field.textColor ?? NSColor.labelColor,
            ]
            field.attributedStringValue = NSAttributedString(string: text, attributes: attributes)
        } else if field.stringValue != text {
            // A label whose digit roll draws its text takes text that keeps
            // its size in place: only the roll's layers change.
            let tookInPlace = (field as? APSKWrappingLabelField)?.takeTextKeepingSize(text) ?? false
            if !tookInPlace { field.stringValue = text }
        }
        // A digit roll on the label (`UI::Effects::DigitRoll`) rolls the
        // characters that changed; without one this does nothing.
        field.apskDigitRollTextDidChange()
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
    /// The text a digit roll last took in place, whose one-line size is
    /// `oneLineCellSize` (the size of the text before it, unchanged).
    private var inPlaceText: String?
    /// The text needs measuring before the next layout.
    private var textNeedsMeasuring = false

    /// How many times this label has typeset its text on one line (specs).
    private(set) var textMeasurements = 0

    private func measuredOneLine() -> NSSize {
        // Text a digit roll took in place has the size measured before it
        // (`takeTextKeepingSize`): no attributed string is built to check.
        if let oneLineCellSize, let inPlaceText, let key = oneLineCellKey, key.font == font, inPlaceText == stringValue {
            return oneLineCellSize
        }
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

    /// The label's frame on one line (its cell's size), measured once per
    /// text and font. A row line sizes the field's slot from it.
    var oneLineSize: NSSize {
        let size = measuredOneLine()
        return NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    /// New text only marks the label: it is measured in the constraint pass
    /// before the next layout (`updateConstraints`), once however many times
    /// the text changes before then, so setting text does no typesetting.
    private func textDidChange() {
        if takesTextInPlace { return }
        oneLineCellSize = nil
        inPlaceText = nil
        textNeedsMeasuring = true
        needsUpdateConstraints = true
        invalidateIntrinsicContentSize()
    }

    /// Set while text that keeps this label's size goes in, so the label
    /// does not measure itself again or ask its row line to.
    private var takesTextInPlace = false
    /// Measures new text in this label's cell settings without touching the
    /// label (made on first use, for labels that carry a digit roll).
    private lazy var measuringCell: NSCell? = {
        let copy = cell?.copy() as? NSCell
        copy?.controlView = nil
        return copy
    }()

    /// Takes *text* with no constraint pass, no layout and no drawing when a
    /// digit roll draws this label (`apskDigitRollOwnsText`) and the text
    /// has the label's current one-line size and fits its width, as a number
    /// that changes digit for digit in equal-width digits does. Answers
    /// false, with the label untouched, otherwise; the caller then sets the
    /// text the ordinary way.
    func takeTextKeepingSize(_ text: String) -> Bool {
        guard apskDigitRollOwnsText, !textNeedsMeasuring, !textChangedSinceLayout, currentEditor() == nil else { return false }
        let current = measuredOneLine()
        guard bounds.width >= current.width - 0.5 else { return false }
        // Digits swapped for digits in the roll's equal-width digits (one
        // advance for all ten, checked when the roll attached) keep the
        // text's width, so only other changes are typeset to check (the
        // lane's row 9: typesetting was a third of a rolled label's patch).
        if !(apskDigitRollMeasuresEqualWidthDigits && Self.changesOnlyDigits(from: stringValue, to: text)) {
            guard let measuringCell else { return false }
            inPlaceMeasurements += 1
            measuringCell.font = font
            measuringCell.stringValue = text
            let size = measuringCell.cellSize(forBounds: unbounded)
            guard abs(size.width - current.width) < 0.25, abs(size.height - current.height) < 0.25 else { return false }
        }
        // The text goes straight into the cell, and the cell's requests to
        // update this label (`updateCell(_:)`, `updateCellInside(_:)`) are
        // dropped while it does: no constraint pass, layout or redraw, and
        // nothing moves (the roll draws the text). The label overrides none
        // of AppKit's needsDisplay, needsLayout or needsUpdateConstraints to
        // drop those requests instead: a view class that overrides
        // needsDisplay makes AppKit's display pass walk the whole view tree
        // it is in (`_recursiveGainedDescendantThatOverridesNeedsDisplay`).
        // The cell stays attached: detaching it rebuilds the field's visual
        // provider and lays the label out again.
        takesTextInPlace = true
        if let cell {
            cell.stringValue = text
        } else {
            stringValue = text
        }
        takesTextInPlace = false
        oneLineCellSize = current
        inPlaceText = text
        // Only text wider than the cap has a word minimum of its own, and a
        // word inside it may have changed.
        if oneLineWidth > Self.longestWordCap { updateWordMinimum() }
        return true
    }

    /// How many times new text was typeset to check that it keeps the
    /// label's size (specs).
    private(set) var inPlaceMeasurements = 0

    /// Whether *new* differs from *old* only by ASCII digits swapped for
    /// ASCII digits, position for position. A differing byte that is an
    /// ASCII digit is never part of a multibyte character, so every other
    /// character is unchanged.
    static func changesOnlyDigits(from old: String, to new: String) -> Bool {
        let oldBytes = old.utf8
        let newBytes = new.utf8
        guard oldBytes.count == newBytes.count else { return false }
        for (oldByte, newByte) in zip(oldBytes, newBytes) where oldByte != newByte {
            guard (0x30...0x39).contains(oldByte), (0x30...0x39).contains(newByte) else { return false }
        }
        return true
    }

    override func invalidateIntrinsicContentSize() {
        if takesTextInPlace { return }
        super.invalidateIntrinsicContentSize()
        // A row line places its children by frame and hears of no
        // constraint change (AppKitRowLine.swift).
        (superview as? APSKRowLineView)?.childIntrinsicSizeChanged(self)
    }

    /// The cell asks the label to show its new value: dropped while text
    /// that keeps the label's size goes in (`takeTextKeepingSize`).
    override func updateCell(_ cell: NSCell) {
        if takesTextInPlace { return }
        super.updateCell(cell)
    }

    override func updateCellInside(_ cell: NSCell) {
        if takesTextInPlace { return }
        super.updateCellInside(cell)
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
        for view in row.arrangedSubviews {
            (label(in: view) as? APSKWrappingLabelField)?.invalidateShare()
        }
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
        let spacing = row.spacing * CGFloat(max(visible.count - 1, 0))
        let free = row.bounds.width - spacing - controls.reduce(0) { $0 + $1.fittingSize.width }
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

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        // A row line places its children by frame and hears of no
        // constraint change (AppKitRowLine.swift).
        (superview as? APSKRowLineView)?.childIntrinsicSizeChanged(self)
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
        field.font = NSFont.systemFont(ofSize: size, weight: fontWeight(overrides.fontWeight))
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
        let state = APSKAppKitLabelState(field: field, strikethrough: overrides.strikethrough?.boolValue ?? false)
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
            font: NSFont.systemFont(ofSize: size, weight: fontWeight(overrides.fontWeight)),
            color: textColor(overrides),
            alignment: alignment,
            lineCap: overrides.numberOfLines?.intValue ?? 0,
            strikethrough: overrides.strikethrough?.boolValue ?? false)
        if let opacity = overrides.opacity { label.alphaValue = CGFloat(opacity.doubleValue) }
        if let identifier = overrides.accessibilityIdentifier { label.setAccessibilityIdentifier(identifier) }
        if let name = overrides.apskAccessibilityLabel { label.setAccessibilityLabel(name) }
        return label
    }
    
    /// The semantic role colors track the appearance; an explicit color
    /// wins over a role, as in the SwiftUI facade.
    private static func textColor(_ overrides: LabelOverrides) -> NSColor {
        if let color = overrides.foregroundColor { return color }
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
    return (view is NSTextField || view is APSKDrawnLabel || view is APSKAppKitButtonView || view is APSKAppKitToggleView
        || view is APSKAppKitStepperView) ? 1 : 0
}
#endif
