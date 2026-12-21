// AppKitTextField — the text field a `UI::TextField` mounts on macOS: a
// plain NSTextField (NSSecureTextField for secure entry) with the rounded
// bezel, the system font and the system focus ring, as a hand-written AppKit
// form builds it. Mounting one costs a fraction of a SwiftUI hosting view
// (C1 first-mount A/B), and it declares its content type through
// TextContent.swift like every other text input. While it edits, the
// window's shared field editor takes the theme caret and selection
// (TextEntryTheme.swift), and gets its own colors back when editing ends.

#if os(macOS)
import AppKit
import Foundation

/// A text field that sets the theme caret and selection on its field
/// editor itself; `TextEntryFocusWatcher` leaves its editor alone.
protocol APSKThemesOwnFieldEditor: NSTextField {}

/// The theme colors on a field's editor while it edits: set when the field
/// takes the focus, once, and put back when editing ends, since a window's
/// fields share one editor. A field whose caret and selection are the
/// system's own (no brand, no runtime tint) touches nothing.
enum APSKAppKitTextFieldTheme {
    @MainActor static func fieldDidTakeFocus(_ field: NSTextField) {
        if let root = field.window?.contentView { BackgroundClick.install(on: root) }
        guard TextEntryTheme.needsFocusProbe(invalid: false),
              let editor = field.currentEditor() as? NSTextView else { return }
        TextEntryFocusWatcher.theme(editor, invalid: false)
    }

    static func fieldWillEndEditing(_ notification: Notification) {
        // The editor that ends is the notification's object.
        guard let editor = notification.object as? NSTextView else { return }
        TextEntryFocusWatcher.restore(editor)
    }
}

/// The plain text field. Each edit reports the new text.
final class APSKAppKitTextField: NSTextField, APSKThemesOwnFieldEditor {
    var onTextChange: ((String) -> Void)?

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        onTextChange?(stringValue)
    }

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { APSKAppKitTextFieldTheme.fieldDidTakeFocus(self) }
        return took
    }

    override func textDidEndEditing(_ notification: Notification) {
        APSKAppKitTextFieldTheme.fieldWillEndEditing(notification)
        super.textDidEndEditing(notification)
    }
}

/// The secure form, for passwords.
final class APSKAppKitSecureTextField: NSSecureTextField, APSKThemesOwnFieldEditor {
    var onTextChange: ((String) -> Void)?

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        onTextChange?(stringValue)
    }

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { APSKAppKitTextFieldTheme.fieldDidTakeFocus(self) }
        return took
    }

    override func textDidEndEditing(_ notification: Notification) {
        APSKAppKitTextFieldTheme.fieldWillEndEditing(notification)
        super.textDidEndEditing(notification)
    }
}

enum APSKAppKitTextFieldLayout {
    /// The narrowest a field gets in a row that has no room: wide enough for
    /// a few words, as the SwiftUI field it replaces.
    static let minimumWidth: CGFloat = 96
}

/// Makes the field: *placeholder* and *text*, secure when *isSecure* is 1,
/// disabled when *isDisabled* is 1. Each edit fires *actionToken* (0 for
/// none) with the new text. *contentKind* is an `APSKTextContentKind` raw
/// value. Returns a +1 retained view.
@_cdecl("apsk_make_appkit_text_field")
public func apskMakeAppKitTextField(
    _ cPlaceholder: UnsafePointer<CChar>?, _ cText: UnsafePointer<CChar>?,
    _ isSecure: Int32, _ isDisabled: Int32, _ actionToken: UInt64,
    _ cAccessibilityLabel: UnsafePointer<CChar>?, _ contentKind: Int32
) -> UnsafeMutableRawPointer {
    let text = APSKCStrings.string(cText) ?? ""
    let field: NSTextField
    let report: ((String) -> Void)? = actionToken == 0 ? nil : { value in
        CallbackBridge.fireString(token: actionToken, value: value)
    }
    if isSecure != 0 {
        let secure = APSKAppKitSecureTextField(string: text)
        secure.onTextChange = report
        field = secure
    } else {
        let plain = APSKAppKitTextField(string: text)
        plain.onTextChange = report
        field = plain
    }
    field.translatesAutoresizingMaskIntoConstraints = false
    field.bezelStyle = .roundedBezel
    field.usesSingleLineMode = true
    field.cell?.isScrollable = true
    field.cell?.wraps = false
    if let placeholder = APSKCStrings.string(cPlaceholder), !placeholder.isEmpty {
        field.placeholderString = placeholder
    }
    if let name = APSKCStrings.string(cAccessibilityLabel), !name.isEmpty {
        field.setAccessibilityLabel(name)
    }
    field.isEnabled = isDisabled == 0
    // A field takes the width its row gives it, down to a few words.
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    field.widthAnchor.constraint(greaterThanOrEqualToConstant: APSKAppKitTextFieldLayout.minimumWidth).isActive = true
    (APSKTextContentKind(rawValue: contentKind) ?? .plain).declare(on: field)
    return Unmanaged.passRetained(field).toOpaque()
}
#endif
