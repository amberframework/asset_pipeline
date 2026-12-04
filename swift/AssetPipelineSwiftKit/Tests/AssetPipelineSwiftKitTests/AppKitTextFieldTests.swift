// AppKitTextFieldTests — the plain AppKit text field a `UI::TextField`
// mounts on macOS (AppKitLeaves/AppKitTextField.swift).

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

final class AppKitTextFieldTests: XCTestCase {
    private func make(secure: Bool, disabled: Bool = false, kind: APSKTextContentKind = .plain) -> NSTextField {
        let pointer = apskMakeAppKitTextField("Email", "seth@", secure ? 1 : 0, disabled ? 1 : 0, 0, "Email address",
                                              kind.rawValue)
        return Unmanaged<NSTextField>.fromOpaque(pointer).takeRetainedValue()
    }

    func testItIsAPlainRoundedTextFieldWithThePlaceholderAndText() {
        let field = make(secure: false)
        XCTAssertTrue(field is APSKAppKitTextField)
        XCTAssertEqual(field.bezelStyle, .roundedBezel)
        XCTAssertEqual(field.placeholderString, "Email")
        XCTAssertEqual(field.stringValue, "seth@")
        XCTAssertTrue(field.isEditable)
        XCTAssertTrue(field.isEnabled)
        XCTAssertEqual(field.accessibilityLabel(), "Email address")
        XCTAssertEqual(apskViewIsAppKitLeaf(Unmanaged.passUnretained(field).toOpaque()), 1)
    }

    func testSecureEntryIsASecureTextField() {
        XCTAssertTrue(make(secure: true) is APSKAppKitSecureTextField)
    }

    func testDisabledRefusesInput() {
        XCTAssertFalse(make(secure: false, disabled: true).isEnabled)
    }

    func testItDeclaresItsContentType() {
        XCTAssertEqual(make(secure: false).contentType, APSKTextContentKind.plainTextContentType)
        XCTAssertEqual(make(secure: true).contentType, APSKTextContentKind.plainTextContentType)
        XCTAssertEqual(make(secure: false, kind: .username).contentType, .username)
        XCTAssertEqual(make(secure: true, kind: .password).contentType, .password)
    }

    func testEachEditReportsTheNewText() {
        let field = APSKAppKitTextField(string: "")
        let editor = NSTextView()
        var reported: [String] = []
        field.onTextChange = { text in reported.append(text) }
        field.stringValue = "s"
        field.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
        field.stringValue = "se"
        field.textDidChange(Notification(name: NSText.didChangeNotification, object: editor))
        XCTAssertEqual(reported, ["s", "se"])
    }

    /// With a brand tint, each field themes the shared field editor while it
    /// edits and gives it back with the theme caret and the editor's own
    /// selection colors when editing ends (plain and secure).
    func testTheFieldEditorTakesTheThemeWhileAFieldEditsAndGetsItsColorsBack() throws {
        APSKRuntime.setBrandTint(red: 0.9, green: 0.2, blue: 0.1, alpha: 1)
        defer { APSKRuntime.clearBrandTint() }
        for secure in [false, true] {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 120), styleMask: [.titled],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let field = make(secure: secure)
            field.frame = NSRect(x: 10, y: 10, width: 200, height: 22)
            window.contentView?.addSubview(field)
            XCTAssertTrue(window.makeFirstResponder(field))
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            XCTAssertEqual(editor.insertionPointColor, APSKThemeMountColors.current.caret, "themed caret (secure: \(secure))")
            XCTAssertNotNil(editor.selectedTextAttributes[.backgroundColor])
            let themedBackground = editor.selectedTextAttributes[.backgroundColor] as? NSColor
            XCTAssertEqual(themedBackground, APSKThemeMountColors.current.selectionBackground)
            XCTAssertTrue(window.makeFirstResponder(nil))
            XCTAssertNotEqual(editor.selectedTextAttributes[.backgroundColor] as? NSColor, themedBackground,
                              "the editor gets its own selection colors back (secure: \(secure))")
            window.close()
        }
    }
}
#endif
