// TextEditorOverrides — per-TextEditor overrides above ViewOverrides.

import Foundation

@objc(APSKTextEditorOverrides)
public class TextEditorOverrides: TextInputOverrides {
    @objc public var editable: NSNumber? = nil
    @objc public var syntaxHighlighting: String? = nil

    /// NSNumber bool: the value is invalid, so the caret takes
    /// `APSKThemeColors.caretError`. nil = valid.
    @objc public var invalid: NSNumber? = nil

    @objc public override init() { super.init() }
}
