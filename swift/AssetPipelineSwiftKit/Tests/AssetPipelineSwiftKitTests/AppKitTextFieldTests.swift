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
}
#endif
