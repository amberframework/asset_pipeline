// SecureFieldOverrides — carries only the text content kind every text
// input shares (TextInputOverrides). SwiftUI's `SecureField` ships the
// rest at its default (obscured glyphs, accessibility traits).

import Foundation

@objc(APSKSecureFieldOverrides)
public class SecureFieldOverrides: TextInputOverrides {
    /// NSNumber bool: the value is invalid, so the caret takes
    /// `APSKThemeColors.caretError`. nil = valid.
    @objc public var invalid: NSNumber? = nil

    @objc public override init() { super.init() }
}
