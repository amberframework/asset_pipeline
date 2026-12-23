// TextFieldOverrides — per-TextField overrides above ViewOverrides.
//
// Fields:
//   secureEntry  : NSNumber bool. nil = SwiftUI default (`TextField`,
//                  not `SecureField`).
//   keyboardType : "default" | "email" | "number" | "phone" | "url" — only
//                  consumed on iOS via `.keyboardType(_:)`. nil = default.

import Foundation

@objc(APSKTextFieldOverrides)
public class TextFieldOverrides: TextInputOverrides {
    @objc public var secureEntry: NSNumber? = nil
    @objc public var keyboardType: String? = nil

    /// NSNumber bool: the value is invalid, so the caret takes
    /// `APSKThemeColors.caretError`. nil = valid.
    @objc public var invalid: NSNumber? = nil

    /// NSNumber bool: the field draws no border or background of its own
    /// (`UI::TextFieldStyle::Plain`). nil = the rounded border style.
    @objc public var plainStyle: NSNumber? = nil

    /// The placeholder's color. nil = primary at half opacity.
    @objc public var placeholderColor: APSKPlatformColor? = nil

    @objc public override init() { super.init() }
}
