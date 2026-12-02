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
// Cost at mount: every color is read from `APSKThemeMountColors`, worked
// out once per brand tint. A field whose caret and selection are the
// system's own (no brand, no tint, valid) gets nothing at all: no tint, no
// probe view. A themed field gets a probe view, and all the probes in one
// window share a single focus watcher, installed when the first probe
// joins that window; it sets the colors once each time a text view takes
// the keyboard focus, never per frame. A window's field editors are shared
// by its fields, so when focus reaches a field no probe claims, or the
// window's last themed field leaves, the watcher puts the theme caret and
// the editor's own selection colors back (`restore`).

import SwiftUI

#if canImport(AppKit) && !canImport(UIKit)
import AppKit
#else
import UIKit
#endif

enum TextEntryTheme {
    /// The caret color for a field.
    static func caretColor(invalid: Bool) -> APSKThemePlatformColor {
        let colors = APSKThemeMountColors.current
        return invalid ? colors.caretError : colors.caret
    }

    /// True when the caret is the platform's own accent (no brand anywhere),
    /// so the field keeps the system default and needs no tint.
    static func keepsSystemCaret(invalid: Bool) -> Bool {
        !invalid && APSKThemeMountColors.current.caretTint == nil
    }

    /// True when a focused text view needs colors set by hand: a themed
    /// caret (a macOS `SecureField` ignores `.tint`) or a brand selection.
    static func needsFocusProbe(invalid: Bool) -> Bool {
        !keepsSystemCaret(invalid: invalid) || APSKThemeMountColors.current.selectionBackground != nil
    }
}

struct TextEntryThemeModifier: ViewModifier {
    let invalid: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        let colors = APSKThemeMountColors.current
        if let caret = invalid ? colors.caretErrorTint : colors.caretTint {
            #if canImport(AppKit) && !canImport(UIKit)
            content.tint(caret).background(TextEntryFocusProbe(invalid: invalid))
            #else
            content.tint(caret)
            #endif
        } else if TextEntryTheme.needsFocusProbe(invalid: invalid) {
            #if canImport(AppKit) && !canImport(UIKit)
            content.background(TextEntryFocusProbe(invalid: invalid))
            #else
            content
            #endif
        } else {
            content
        }
    }
}

extension View {
    /// The theme caret and selection colors on a text-entry control.
    func apskTextEntryTheme(invalid: Bool) -> some View {
        modifier(TextEntryThemeModifier(invalid: invalid))
    }
}

#if canImport(AppKit) && !canImport(UIKit)
/// A zero-size view behind a themed text-entry control. When a text view
/// inside the control's frame takes the keyboard focus, its window's
/// shared `TextEntryFocusWatcher` sets that text view's caret and
/// selection colors.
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
    private weak var joinedWindow: NSWindow?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if let joinedWindow, joinedWindow !== newWindow {
            TextEntryFocusWatcher.leave(joinedWindow, probe: self)
            self.joinedWindow = nil
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, joinedWindow !== window else { return }
        joinedWindow = window
        TextEntryFocusWatcher.join(window, probe: self)
        // A field mounted while a text view already holds the focus.
        if window.firstResponder is NSTextView { themeFocusedTextView() }
    }

    /// Sets the caret and selection colors on the focused text view when it
    /// belongs to this probe's control.
    func themeFocusedTextView() {
        guard let window, let textView = window.firstResponder as? NSTextView,
              belongsToThisControl(textView) else { return }
        TextEntryFocusWatcher.theme(textView, invalid: invalid)
    }

    static func apply(to textView: NSTextView, invalid: Bool) {
        let colors = APSKThemeMountColors.current
        textView.insertionPointColor = invalid ? colors.caretError : colors.caret
        if let background = colors.selectionBackground {
            var attributes = textView.selectedTextAttributes
            attributes[.backgroundColor] = background
            attributes[.foregroundColor] = colors.selectionText
            textView.selectedTextAttributes = attributes
        }
    }

    /// A field editor edits on behalf of its text field (its delegate); a
    /// text view (TextEditor) sits in a scroll view. Either belongs to this
    /// control when its center falls inside the probe's frame.
    func belongsToThisControl(_ textView: NSTextView) -> Bool {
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

/// One `firstResponder` observer per window, shared by every themed field
/// in it. It is installed when the first probe joins the window and removed
/// when the last one leaves. Main thread only.
final class TextEntryFocusWatcher {
    private static var watcherByWindow: [ObjectIdentifier: TextEntryFocusWatcher] = [:]

    private let listOfProbes = NSHashTable<TextEntryFocusProbeView>.weakObjects()
    private weak var window: NSWindow?
    private var focusObservation: NSKeyValueObservation?

    static func join(_ window: NSWindow, probe: TextEntryFocusProbeView) {
        let key = ObjectIdentifier(window)
        // A closed window's entry can share its address with a new window;
        // the weak `window` tells them apart.
        let existing = watcherByWindow[key].flatMap { $0.window === window ? $0 : nil }
        let watcher = existing ?? {
            let created = TextEntryFocusWatcher()
            created.window = window
            created.focusObservation = window.observe(\.firstResponder, options: [.new]) { [weak created] window, _ in
                // SwiftUI configures the field editor while focus moves;
                // theme it once that settles.
                DispatchQueue.main.async { created?.themeFocusedTextView(in: window) }
            }
            watcherByWindow[key] = created
            return created
        }()
        watcher.listOfProbes.add(probe)
    }

    static func leave(_ window: NSWindow, probe: TextEntryFocusProbeView) {
        let key = ObjectIdentifier(window)
        guard let watcher = watcherByWindow[key], watcher.window === window else { return }
        watcher.listOfProbes.remove(probe)
        if watcher.listOfProbes.allObjects.isEmpty {
            // Every text view a field in this window themed goes back to
            // the theme caret and its own selection colors.
            for textView in themedTextViews(in: window) { restore(textView) }
            watcher.focusObservation = nil
            watcherByWindow[key] = nil
        }
    }

    private func themeFocusedTextView(in window: NSWindow) {
        guard let textView = window.firstResponder as? NSTextView else { return }
        // An AppKit text field themes its own editor (AppKitTextField.swift).
        if textView.isFieldEditor, textView.delegate is APSKThemesOwnFieldEditor { return }
        for probe in listOfProbes.allObjects where probe.belongsToThisControl(textView) {
            TextEntryFocusWatcher.theme(textView, invalid: probe.invalid)
            return
        }
        // A field no probe claims (plain, unbranded): the window's shared
        // field editor may still carry another field's colors.
        TextEntryFocusWatcher.restore(textView)
    }

    /// The selection colors a text view showed before a field themed it.
    /// The field editors are shared by the fields of a window, so focus
    /// moving to a field no probe claims puts them back.
    final class OriginalSelection {
        let attributes: [NSAttributedString.Key: Any]
        /// What the kit last wrote, so a restore touches only colors that are
        /// still the kit's (SwiftUI rewrites a TextField editor on focus).
        var writtenCaret: NSColor?
        var writtenBackground: NSColor?

        init(_ textView: NSTextView) {
            attributes = textView.selectedTextAttributes
        }
    }

    private static let originalSelectionByTextView = NSMapTable<NSTextView, OriginalSelection>.weakToStrongObjects()

    /// Themes `textView`, keeping its own selection colors the first time.
    static func theme(_ textView: NSTextView, invalid: Bool) {
        let record = originalSelectionByTextView.object(forKey: textView) ?? {
            let created = OriginalSelection(textView)
            originalSelectionByTextView.setObject(created, forKey: textView)
            return created
        }()
        TextEntryFocusProbeView.apply(to: textView, invalid: invalid)
        record.writtenCaret = textView.insertionPointColor
        record.writtenBackground = textView.selectedTextAttributes[.backgroundColor] as? NSColor
    }

    /// Puts a text view a field themed back to the theme caret (the system
    /// accent without a brand), as every field had before the probes became
    /// lazy, and its own selection colors. A text view no field themed (an
    /// app's own, a combo box) is left as it is.
    static func restore(_ textView: NSTextView) {
        guard let original = originalSelectionByTextView.object(forKey: textView) else { return }
        if let written = original.writtenCaret, textView.insertionPointColor.isEqual(written) {
            textView.insertionPointColor = APSKThemeMountColors.current.caret
        }
        if let written = original.writtenBackground,
           (textView.selectedTextAttributes[.backgroundColor] as? NSColor)?.isEqual(written) == true {
            textView.selectedTextAttributes = original.attributes
        }
        originalSelectionByTextView.removeObject(forKey: textView)
    }

    /// The live text views a field themed that sit in `window` (or in no
    /// window: a field editor leaves the window when editing ends).
    static func themedTextViews(in window: NSWindow) -> [NSTextView] {
        (originalSelectionByTextView.keyEnumerator().allObjects as? [NSTextView] ?? [])
            .filter { $0.window == nil || $0.window === window }
    }
}
#endif
