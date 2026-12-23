// TextInputOverrides — the override carrier every text input shares
// (TextField, SecureField, SearchField, TextEditor, TextArea).
//
// Fields:
//   textContentKind : NSNumber, a `UI::TextContentType` raw value
//                     (`APSKTextContentKind`). nil = plain text, so a field
//                     always declares a content type (TextContent.swift).

import Foundation

@objc(APSKTextInputOverrides)
public class TextInputOverrides: ViewOverrides {
    @objc public var textContentKind: NSNumber? = nil

    /// What the input holds; nil or an unknown number is plain text.
    var contentKind: APSKTextContentKind { APSKTextContentKind(override: textContentKind) }

    @objc public override init() { super.init() }
}
