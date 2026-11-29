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

/// A label state whose text Crystal can set (`apsk_label_set_text`).
public protocol APSKTextCarrier: AnyObject {
    func apskSetText(_ text: String)
}

extension APSKLabelState: APSKTextCarrier {
    public func apskSetText(_ newText: String) {
        if text != newText { text = newText }
    }
}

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
            field.stringValue = text
        }
    }
}

/// A label that wraps: its preferred width follows the width layout gives
/// it, so its intrinsic height is that of the wrapped text (a plain
/// `NSTextField` measures one unbroken line).
///
/// That width is released (set to 0, so the next layout measures one
/// unbroken line again) in the two cases where keeping it would wrap text
/// that has room:
/// - new text that no longer fits the width, on a label whose old text fit
///   on one line ("item 99" to "item 100" in a row with room to spare);
/// - a wrapped label one of whose enclosing views got wider (a window or a
///   column widened again). Stacks that do not stretch their children only
///   widen at some ancestor, so every ancestor is watched.
///
/// A paragraph that wraps because its column is narrow keeps its width
/// through text changes. Text set through `objectValue` or `integerValue`
/// skips the release; `UI::Label` sets `stringValue` or
/// `attributedStringValue` only.
final class APSKWrappingLabelField: NSTextField {
    /// Whether the text fit on one line at the last layout.
    private var textFitOnOneLine = true
    /// The text's width on one unbroken line, measured once per text.
    private var cachedOneLineWidth: CGFloat?
    private var ancestorObservers: [NSObjectProtocol] = []

    deinit {
        ancestorObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    override var stringValue: String {
        didSet { textDidChange() }
    }

    override var attributedStringValue: NSAttributedString {
        didSet { textDidChange() }
    }

    private var oneLineWidth: CGFloat {
        if let cachedOneLineWidth { return cachedOneLineWidth }
        let unbounded = NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let width = cell?.cellSize(forBounds: unbounded).width ?? 0
        cachedOneLineWidth = width
        return width
    }

    private func releaseWrapWidth() {
        preferredMaxLayoutWidth = 0
        invalidateIntrinsicContentSize()
    }

    private func textDidChange() {
        cachedOneLineWidth = nil
        guard preferredMaxLayoutWidth != 0, textFitOnOneLine, oneLineWidth > preferredMaxLayoutWidth else { return }
        releaseWrapWidth()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        watchAncestors()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watchAncestors()
    }

    /// One observer per enclosing view; only a wider view releases the
    /// width, so a height change (this label's own, after a release) never
    /// starts another release.
    private func watchAncestors() {
        ancestorObservers.forEach { NotificationCenter.default.removeObserver($0) }
        ancestorObservers.removeAll()
        var ancestor = superview
        while let view = ancestor {
            var lastWidth = view.bounds.width
            view.postsFrameChangedNotifications = true
            let observer = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: view, queue: nil
            ) { [weak self, weak view] _ in
                guard let self, let view else { return }
                let width = view.bounds.width
                let grew = width > lastWidth + 0.5
                lastWidth = width
                guard grew, self.preferredMaxLayoutWidth != 0, !self.textFitOnOneLine else { return }
                self.releaseWrapWidth()
            }
            ancestorObservers.append(observer)
            ancestor = view.superview
        }
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        if width > 0, preferredMaxLayoutWidth != width {
            preferredMaxLayoutWidth = width
            invalidateIntrinsicContentSize()
        }
        if width > 0 { textFitOnOneLine = oneLineWidth <= width + 0.5 }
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
        let field: NSTextField = lineCap == 1 ? NSTextField(labelWithString: "") : APSKWrappingLabelField(labelWithString: "")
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
    return view is NSTextField ? 1 : 0
}
#endif
