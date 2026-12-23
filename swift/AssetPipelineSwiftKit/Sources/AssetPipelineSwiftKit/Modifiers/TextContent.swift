// TextContent — what every text input declares to the platform about the
// text it holds, as Crystal names it (`UI::TextContentType`).
//
// On macOS an NSTextField or NSTextView with no `contentType` hands its
// focus to AppKit's password AutoFill heuristic (NSAutoFillHeuristicController
// -> SafariPlatformSupport). On macOS 26.5 and 27.2.1 that builds a new
// suggestion window and remote view on every focus-in: about 10 ms more
// main-thread work each time, and the windows are kept. A field that declares
// a non-empty content type skips the heuristic. So every input this kit makes
// declares one: the kind Crystal asked for (a username, a one-time code, ...),
// or `plainTextContentType` for ordinary text, a type AppKit has no AutoFill
// for. A declared password shows AppKit's AutoFill panel on every focus-in,
// so a secure field declares one only when Crystal asks.
//
// Every text input goes through this file: the SwiftUI facades through
// `View.apskTextContent(_:)`, the AppKit leaves and the renderer's own
// AppKit inputs through `APSKTextContentKind.declare(on:)` and
// `apsk_declare_text_content`.

import SwiftUI
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// What a text input holds, as `UI::TextContentType` raw values.
enum APSKTextContentKind: Int32, CaseIterable {
    /// Ordinary text: no AutoFill, and no AutoFill heuristic on focus.
    case plain = 0
    case emailAddress = 1
    case url = 2
    case telephoneNumber = 3
    case username = 4
    case password = 5
    case newPassword = 6
    case oneTimeCode = 7

    /// What the read-back C entries return for no editable text input, for
    /// an input with no content type, and for a type this list does not name.
    static let noTextInputCode: Int32 = -1
    static let undeclaredCode: Int32 = -2
    static let unnamedCode: Int32 = -3

    /// The kind an override carries; nil or a number this list does not
    /// name is `.plain`.
    init(override value: NSNumber?) {
        self = value.flatMap { number in Self(rawValue: number.int32Value) } ?? .plain
    }
}

#if os(macOS)
extension APSKTextContentKind {
    /// The content type a plain input declares. AppKit offers AutoFill only
    /// for the types it names (`NSTextContentType.username` and the rest),
    /// so this one turns AutoFill off for the field, as a declared type
    /// would, without guessing at what the field holds. Reverse-DNS, so it
    /// never meets a type Apple adds later; an empty value would count as no
    /// type at all.
    static let plainTextContentType = NSTextContentType(rawValue: "com.amberframework.asset-pipeline.plain-text")

    /// The AppKit content type; never nil, so the field never pays the
    /// AutoFill heuristic. The macOS 14 types fall back to the plain type
    /// on macOS 13.
    var contentType: NSTextContentType {
        switch self {
        case .plain: return Self.plainTextContentType
        case .username: return .username
        case .password: return .password
        case .oneTimeCode: return .oneTimeCode
        case .emailAddress, .url, .telephoneNumber, .newPassword:
            guard #available(macOS 14.0, *) else { return Self.plainTextContentType }
            switch self {
            case .emailAddress: return .emailAddress
            case .url: return .URL
            case .telephoneNumber: return .telephoneNumber
            default: return .newPassword
            }
        }
    }

    /// The kind *contentType* declares; nil when the input declares no
    /// content type (it pays the heuristic) or one this list does not name.
    init?(contentType: NSTextContentType?) {
        guard let contentType else { return nil }
        guard let kind = Self.allCases.first(where: { kind in kind.contentType == contentType }) else { return nil }
        self = kind
    }

    /// Declares the kind on an AppKit text input: an NSTextField (and its
    /// secure, search and combo box subclasses) or an NSTextView. Returns
    /// false for any other view.
    @discardableResult
    func declare(on view: NSView) -> Bool {
        if let field = view as? NSTextField {
            field.contentType = contentType
            return true
        }
        if let textView = view as? NSTextView {
            textView.contentType = contentType
            return true
        }
        return false
    }

    /// The first editable text input at or under *view*, the one that takes
    /// the focus. Lays the view out first, so a SwiftUI host has built its
    /// AppKit field.
    static func firstTextInput(in view: NSView) -> NSView? {
        view.layoutSubtreeIfNeeded()
        return firstEditable(in: view)
    }

    static func firstEditable(in view: NSView) -> NSView? {
        if let field = view as? NSTextField, field.isEditable { return field }
        if let textView = view as? NSTextView, textView.isEditable { return textView }
        for subview in view.subviews {
            if let found = firstEditable(in: subview) { return found }
        }
        return nil
    }

    /// The content type the text input at or under *view* declares.
    static func declaredContentType(in view: NSView) -> (found: Bool, contentType: NSTextContentType?) {
        guard let input = firstTextInput(in: view) else { return (false, nil) }
        if let field = input as? NSTextField { return (true, field.contentType) }
        if let textView = input as? NSTextView { return (true, textView.contentType) }
        return (false, nil)
    }
}
#endif

#if !os(macOS)
extension APSKTextContentKind {
    /// The UIKit content type; nil for plain text, which UIKit leaves alone.
    var uiContentType: UITextContentType? {
        switch self {
        case .plain: return nil
        case .emailAddress: return .emailAddress
        case .url: return .URL
        case .telephoneNumber: return .telephoneNumber
        case .username: return .username
        case .password: return .password
        case .newPassword: return .newPassword
        case .oneTimeCode: return .oneTimeCode
        }
    }
}
#endif

extension View {
    /// Declares *kind* to every text field and text editor in this view.
    func apskTextContent(_ kind: APSKTextContentKind) -> some View {
        #if os(macOS)
        return textContentType(kind.contentType)
        #else
        return textContentType(kind.uiContentType)
        #endif
    }
}

#if os(macOS)
/// The hosting view of a SwiftUI text input. After each layout it declares
/// its kind on the AppKit text input SwiftUI built inside (an NSTextField, or
/// the NSTextView of a TextEditor, which SwiftUI's `textContentType` leaves
/// undeclared). Once declared it only checks that the input is still inside
/// it (a short walk up the superviews). A host with no editable input (a
/// read-only editor) searches again only when it joins a window or changes
/// size, not on every layout.
final class APSKTextInputHostingView: NSHostingView<AnyView> {
    let textContent: APSKTextContentKind
    private weak var declaredInput: NSView?
    /// Set when a search in the current window found no editable input.
    private var foundNoInputInThisWindow = false
    /// The size the last fruitless search ran at.
    private var sizeOfFruitlessSearch = NSSize.zero

    init(rootView: AnyView, textContent: APSKTextContentKind) {
        self.textContent = textContent
        super.init(rootView: rootView)
    }

    required init(rootView: AnyView) {
        textContent = .plain
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        declareOnTextInput()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let root = window?.contentView { BackgroundClick.install(on: root) }
        foundNoInputInThisWindow = false
    }

    /// Declares the kind on the text input inside, once per input.
    func declareOnTextInput() {
        if let input = declaredInput, input.superview != nil, input.isDescendant(of: self) { return }
        if foundNoInputInThisWindow, bounds.size == sizeOfFruitlessSearch { return }
        guard let input = APSKTextContentKind.firstEditable(in: self) else {
            foundNoInputInThisWindow = window != nil
            sizeOfFruitlessSearch = bounds.size
            return
        }
        textContent.declare(on: input)
        declaredInput = input
    }
}
#endif

#if os(macOS)
/// Declares the `APSKTextContentKind` raw value *kind* (an unknown value is
/// plain) on the AppKit text input *viewPointer* points at, for the inputs
/// the Crystal renderer builds itself (NSComboBox). Returns 1, or 0 when the
/// view is not an NSTextField or NSTextView (or the pointer is NULL).
@_cdecl("apsk_declare_text_content")
public func apskDeclareTextContent(_ viewPointer: UnsafeMutableRawPointer?, _ kind: Int32) -> Int32 {
    guard let viewPointer else { return 0 }
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    let declared = (APSKTextContentKind(rawValue: kind) ?? .plain).declare(on: view)
    return declared ? 1 : 0
}

/// The text input content kind the input at or under *viewPointer* declares,
/// for specs and lanes: an `APSKTextContentKind` raw value; -2 when it
/// declares no content type (it pays the AutoFill heuristic on focus); -3
/// for a type this list does not name; -1 when there is no editable text
/// input there (or the pointer is NULL). Crystal names these
/// `LibSwiftKitTextContent::NO_TEXT_INPUT`, `UNDECLARED` and `UNNAMED`.
@_cdecl("apsk_text_content_kind")
public func apskTextContentKind(_ viewPointer: UnsafeMutableRawPointer?) -> Int32 {
    guard let viewPointer else { return APSKTextContentKind.noTextInputCode }
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    let declared = APSKTextContentKind.declaredContentType(in: view)
    guard declared.found else { return APSKTextContentKind.noTextInputCode }
    guard let contentType = declared.contentType else { return APSKTextContentKind.undeclaredCode }
    return APSKTextContentKind(contentType: contentType)?.rawValue ?? APSKTextContentKind.unnamedCode
}
#endif
