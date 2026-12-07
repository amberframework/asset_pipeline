// TextContentTests — every text input the kit makes declares a content type
// (Modifiers/TextContent.swift), so AppKit's password AutoFill heuristic
// never runs on its focus. Each facade is built as the Crystal renderer
// builds it and the content type of the editable NSTextField or NSTextView
// inside it is read back.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

final class TextContentTests: XCTestCase {
    /// The facades and the overrides each one takes, one of every text input.
    private func makeEveryTextInput(kind: APSKTextContentKind?) -> [(String, NSView)] {
        func number(_ overrides: TextInputOverrides) {
            if let kind { overrides.textContentKind = NSNumber(value: kind.rawValue) }
        }
        let field = TextFieldOverrides()
        number(field)
        let secure = SecureFieldOverrides()
        number(secure)
        let search = SearchFieldOverrides()
        number(search)
        let editor = TextEditorOverrides()
        number(editor)
        let area = TextAreaOverrides()
        number(area)
        return [
            ("TextField", TextFieldFacade.makeTextField(placeholder: "Notes", initialText: "", overrides: field,
                                                       actionToken: 0)),
            ("SecureField", SecureFieldFacade.makeSecureField(placeholder: "Password", initialText: "",
                                                              overrides: secure, actionToken: 0)),
            ("SearchField", SearchFieldFacade.makeSearchField(placeholder: "Search", initialText: "",
                                                              overrides: search, actionToken: 0)),
            ("TextEditor", TextEditorFacade.makeTextEditor(placeholder: "", initialText: "", overrides: editor,
                                                           actionToken: 0)),
            ("TextArea", TextAreaFacade.makeTextArea(placeholder: "", initialText: "", overrides: area,
                                                     actionToken: 0)),
        ]
    }

    private func declaredKind(_ view: NSView) -> Int32 {
        view.frame = NSRect(x: 0, y: 0, width: 320, height: 120)
        return apskTextContentKind(Unmanaged.passUnretained(view).toOpaque())
    }

    func testEveryTextInputDeclaresPlainTextByDefault() {
        for (name, view) in makeEveryTextInput(kind: nil) {
            XCTAssertEqual(declaredKind(view), APSKTextContentKind.plain.rawValue, name)
        }
    }

    func testEveryTextInputKeepsTheKindTheAppDeclares() throws {
        guard #available(macOS 14.0, *) else { throw XCTSkip("the macOS 14 content types") }
        for kind in APSKTextContentKind.allCases {
            for (name, view) in makeEveryTextInput(kind: kind) {
                XCTAssertEqual(declaredKind(view), kind.rawValue, "\(name) \(kind)")
            }
        }
    }

    func testTheWindowsOwnLayoutPassDeclaresBeforeAnyFocus() {
        // A window (never shown) lays its views out before it can take a
        // click; that pass alone declares the type, with no read-back forcing
        // a layout of its own.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 160), styleMask: [.titled],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for (name, view) in makeEveryTextInput(kind: .oneTimeCode) {
            window.contentView = view
            window.layoutIfNeeded()
            let input = APSKTextContentKind.firstEditable(in: view)
            let declared = (input as? NSTextField)?.contentType ?? (input as? NSTextView)?.contentType
            XCTAssertEqual(declared, .oneTimeCode, name)
        }
    }

    func testThePlainTypeIsNotAnAutoFillType() {
        let plain = APSKTextContentKind.plainTextContentType
        XCTAssertFalse(plain.rawValue.isEmpty, "an empty type is no declaration: AppKit runs the heuristic")
        let autoFillTypes: [NSTextContentType] = [.username, .password, .oneTimeCode]
        XCTAssertFalse(autoFillTypes.contains(plain))
    }

    func testAnUnknownOverrideNumberIsPlainText() {
        XCTAssertEqual(APSKTextContentKind(override: nil), .plain)
        XCTAssertEqual(APSKTextContentKind(override: NSNumber(value: 99)), .plain)
        XCTAssertEqual(APSKTextContentKind(override: NSNumber(value: 4)), .username)
    }

    func testTheCEntryDeclaresOnAnAppKitInputAndReadsItBack() {
        for input in [NSTextField(string: ""), NSSecureTextField(string: ""), NSSearchField(string: ""),
                      NSComboBox(frame: .zero)] as [NSTextField] {
            let raw = Unmanaged.passUnretained(input).toOpaque()
            XCTAssertNil(input.contentType)
            XCTAssertEqual(apskTextContentKind(raw), -2, "\(type(of: input)) starts undeclared")
            XCTAssertEqual(apskDeclareTextContent(raw, APSKTextContentKind.username.rawValue), 1)
            XCTAssertEqual(input.contentType, .username)
            XCTAssertEqual(apskTextContentKind(raw), APSKTextContentKind.username.rawValue)
            XCTAssertEqual(apskDeclareTextContent(raw, 99), 1, "an unknown kind is plain text")
            XCTAssertEqual(apskTextContentKind(raw), APSKTextContentKind.plain.rawValue)
        }
        let textView = NSTextView(frame: .zero)
        let textViewRaw = Unmanaged.passUnretained(textView).toOpaque()
        XCTAssertEqual(apskDeclareTextContent(textViewRaw, APSKTextContentKind.plain.rawValue), 1)
        XCTAssertEqual(textView.contentType, APSKTextContentKind.plainTextContentType)

        let other = NSView()
        let otherRaw = Unmanaged.passUnretained(other).toOpaque()
        XCTAssertEqual(apskDeclareTextContent(otherRaw, 0), 0)
        XCTAssertEqual(apskTextContentKind(otherRaw), -1)
    }
}
#endif
