// SecureFieldOverrides — carries only the text content kind every text
// input shares (TextInputOverrides). SwiftUI's `SecureField` ships the
// rest at its default (obscured glyphs, accessibility traits).

import Foundation

@objc(APSKSecureFieldOverrides)
public class SecureFieldOverrides: TextInputOverrides {
    @objc public override init() { super.init() }
}
