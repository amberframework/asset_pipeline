// TextEntryTheme — the caret and selection colors of every text-entry
// control (BUILD_PLAN C1, survey rows 21, 42 and 73).
//
// Caret: `APSKThemeColors.caret`, which follows the runtime brand tint, or
// `caretError` for a field marked invalid.
//
//   - SwiftUI's `.tint` already colors the caret of a `TextField` and a
//     `TextEditor` on macOS 13+ (it sets the field editor's or the text
//     view's `insertionPointColor`, measured in `ThemeColorsTests`), and the
//     caret plus the selection handles on iOS (`tintColor`). So `.tint` is
//     the mechanism wherever it works.
//   - A macOS `SecureField` ignores `.tint`: its `NSSecureTextView` keeps the
//     system insertion point and highlight. The focus probe below sets them.
//
// Selection: on macOS, when `selectionBackground` is non-nil (the brand is a
// real color, or the app set a runtime brand tint) the focused text view's
// `selectedTextAttributes` take `selectionBackground` behind
// `selectionText`. With the system accent and no brand tint, the person's
// own highlight color stays. On iOS the highlight and handles follow
// `tintColor`; UIKit has no public control over the selected text's own
// color, so full foreground control is web-only (`::selection`).
//
// Cost: the tint is a static modifier; the probe sets colors once each time
// a text view inside its field takes the keyboard focus (window
// `firstResponder` change), never per frame.

import SwiftUI

#if canImport(AppKit) && !canImport(UIKit)
import AppKit
#else
import UIKit
#endif

enum TextEntryTheme {
    /// The caret color for a field.
    static func caretColor(invalid: Bool) -> APSKThemePlatformColor {
        invalid ? APSKThemeColors.caretError : APSKThemeColors.caret
    }

    /// True when the caret is the platform's own accent (no brand anywhere),
    /// so the field keeps the system default and needs no tint.
    static func keepsSystemCaret(invalid: Bool) -> Bool {
        guard !invalid, APSKThemeColors.runtimeBrandTint == nil else { return false }
        #if canImport(UIKit)
        return APSKThemeColors.caret.isEqual(UIColor.tintColor)
        #else
        return APSKThemeColors.caret.isEqual(NSColor.controlAccentColor)
        #endif
    }

    static func swiftColor(_ color: APSKThemePlatformColor) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: color)
        #else
        return Color(nsColor: color)
        #endif
    }
}

struct TextEntryThemeModifier: ViewModifier {
    let invalid: Bool

    func body(content: Content) -> some View {
        let tinted: AnyView
        if TextEntryTheme.keepsSystemCaret(invalid: invalid) {
            tinted = AnyView(content)
        } else {
            tinted = AnyView(content.tint(TextEntryTheme.swiftColor(TextEntryTheme.caretColor(invalid: invalid))))
        }
        #if canImport(AppKit) && !canImport(UIKit)
        return tinted.background(TextEntryFocusProbe(invalid: invalid))
        #else
        return tinted
        #endif
    }
}

extension View {
    /// The theme caret and selection colors on a text-entry control.
    func apskTextEntryTheme(invalid: Bool) -> some View {
        modifier(TextEntryThemeModifier(invalid: invalid))
    }
}

#if canImport(AppKit) && !canImport(UIKit)
/// A zero-cost view behind a text-entry control. When a text view inside
/// the control's frame takes the keyboard focus, it sets that text view's
/// caret and selection colors.
struct TextEntryFocusProbe: NSViewRepresentable {
    let invalid: Bool

    func makeNSView(context: Context) -> TextEntryFocusProbeView {
        let view = TextEntryFocusProbeView()
        view.invalid = invalid
        return view
    }

    func updateNSView(_ view: TextEntryFocusProbeView, context: Context) {
        guard view.invalid != invalid else { return }
        view.invalid = invalid
        view.themeFocusedTextView()
    }
}

final class TextEntryFocusProbeView: NSView {
    var invalid = false
    private var focusObservation: NSKeyValueObservation?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusObservation = nil
        guard let window else { return }
        focusObservation = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            // SwiftUI configures the field editor while focus moves; theme
            // it once that settles.
            DispatchQueue.main.async { self?.themeFocusedTextView() }
        }
        themeFocusedTextView()
    }

    /// Sets the caret and selection colors on the focused text view when it
    /// belongs to this probe's control.
    func themeFocusedTextView() {
        guard let window, let textView = window.firstResponder as? NSTextView,
              belongsToThisControl(textView) else { return }
        TextEntryFocusProbeView.apply(to: textView, invalid: invalid)
    }

    static func apply(to textView: NSTextView, invalid: Bool) {
        textView.insertionPointColor = TextEntryTheme.caretColor(invalid: invalid)
        if let background = APSKThemeColors.selectionBackground {
            var attributes = textView.selectedTextAttributes
            attributes[.backgroundColor] = background
            attributes[.foregroundColor] = APSKThemeColors.selectionText
            textView.selectedTextAttributes = attributes
        }
    }

    /// A field editor edits on behalf of its text field (its delegate); a
    /// text view (TextEditor) sits in a scroll view. Either belongs to this
    /// control when its center falls inside the probe's frame.
    private func belongsToThisControl(_ textView: NSTextView) -> Bool {
        let shown: NSView
        if textView.isFieldEditor, let field = textView.delegate as? NSView {
            shown = field
        } else {
            shown = textView.enclosingScrollView ?? textView
        }
        guard shown.window === window else { return false }
        let shownFrame = shown.convert(shown.bounds, to: nil)
        let probeFrame = convert(bounds, to: nil)
        return probeFrame.contains(NSPoint(x: shownFrame.midX, y: shownFrame.midY))
    }
}
#endif
