// TextAreaOverrides — per-TextArea overrides above ViewOverrides.

import Foundation

@objc(APSKTextAreaOverrides)
public class TextAreaOverrides: TextInputOverrides {
    @objc public var editable: NSNumber? = nil
    @objc public var scrollable: NSNumber? = nil
    @objc public var lineLimit: NSNumber? = nil

    /// NSNumber bool: the value is invalid, so the caret takes
    /// `APSKThemeColors.caretError`. nil = valid.
    @objc public var invalid: NSNumber? = nil

    @objc public override init() { super.init() }
}
