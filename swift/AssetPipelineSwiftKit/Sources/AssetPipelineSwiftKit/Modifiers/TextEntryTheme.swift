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
// the keyboard focus, never per frame.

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
            // The window's field editor goes back to its own look.
            if let editor = window.fieldEditor(false, for: nil) as? NSTextView { restore(editor) }
            watcher.focusObservation = nil
            watcherByWindow[key] = nil
        }
    }

    private func themeFocusedTextView(in window: NSWindow) {
        guard let textView = window.firstResponder as? NSTextView else { return }
        for probe in listOfProbes.allObjects where probe.belongsToThisControl(textView) {
            TextEntryFocusWatcher.theme(textView, invalid: probe.invalid)
            return
        }
        // A field no probe claims (plain, unbranded): the window's shared
        // field editor may still carry another field's colors.
        TextEntryFocusWatcher.restore(textView)
    }

    /// The caret and selection a text view showed before a field themed
    /// it. A window's field editor is shared by all its fields, so focus
    /// moving to an unthemed field puts that look back.
    final class OriginalLook {
        let caret: NSColor
        let selection: [NSAttributedString.Key: Any]

        init(_ textView: NSTextView) {
            caret = textView.insertionPointColor
            selection = textView.selectedTextAttributes
        }
    }

    private static let originalLookByTextView = NSMapTable<NSTextView, OriginalLook>.weakToStrongObjects()

    /// Themes `textView`, keeping its own look the first time.
    static func theme(_ textView: NSTextView, invalid: Bool) {
        if originalLookByTextView.object(forKey: textView) == nil {
            originalLookByTextView.setObject(OriginalLook(textView), forKey: textView)
        }
        TextEntryFocusProbeView.apply(to: textView, invalid: invalid)
    }

    /// Puts back a themed text view's own look; nothing for one never themed.
    static func restore(_ textView: NSTextView) {
        guard let original = originalLookByTextView.object(forKey: textView) else { return }
        textView.insertionPointColor = original.caret
        textView.selectedTextAttributes = original.selection
        originalLookByTextView.removeObject(forKey: textView)
    }
}
#endif
