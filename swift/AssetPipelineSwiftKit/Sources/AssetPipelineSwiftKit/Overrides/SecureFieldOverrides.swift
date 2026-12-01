// SecureFieldOverrides — empty by design; SwiftUI's `SecureField` ships
// every behaviour we need (obscured glyphs, password-AutoFill, accessibility
// traits) at the default. Override carrier exists for future-proofing.

import Foundation

@objc(APSKSecureFieldOverrides)
public class SecureFieldOverrides: ViewOverrides {
    /// NSNumber bool: the value is invalid, so the caret takes
    /// `APSKThemeColors.caretError`. nil = valid.
    @objc public var invalid: NSNumber? = nil

    @objc public override init() { super.init() }
}
