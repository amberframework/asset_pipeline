// ThemeColorsTests — BUILD_PLAN C1 on Apple platforms: the theme colors
// resolve per appearance, every fill label reaches WCAG 4.5:1, the runtime
// brand tint reaches the caret, control accent and selection, and the text
// fields really draw their caret in the theme color.

import XCTest
import SwiftUI
@testable import AssetPipelineSwiftKit

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

final class ThemeColorsTests: XCTestCase {
    override func tearDown() {
        APSKRuntime.clearBrandTint()
        super.tearDown()
    }

    /// Every fixed palette and fill color the generator writes (the
    /// system-accent roles are checked separately: they follow the system).
    private var fixedColors: [(String, APSKThemePlatformColor)] {
        [
            ("brandSecondary", APSKThemeColors.brandSecondary), ("brandAccent", APSKThemeColors.brandAccent),
            ("surfaceCanvas", APSKThemeColors.surfaceCanvas), ("surfacePanel", APSKThemeColors.surfacePanel),
            ("surfaceElevated", APSKThemeColors.surfaceElevated), ("surfaceSunken", APSKThemeColors.surfaceSunken),
            ("surfaceInverse", APSKThemeColors.surfaceInverse), ("textPrimary", APSKThemeColors.textPrimary),
            ("textSecondary", APSKThemeColors.textSecondary), ("textMuted", APSKThemeColors.textMuted),
            ("textInverse", APSKThemeColors.textInverse), ("textLink", APSKThemeColors.textLink),
            ("borderSubtle", APSKThemeColors.borderSubtle), ("borderDefault", APSKThemeColors.borderDefault),
            ("borderStrong", APSKThemeColors.borderStrong), ("success", APSKThemeColors.success),
            ("warning", APSKThemeColors.warning), ("danger", APSKThemeColors.danger), ("info", APSKThemeColors.info),
            ("caretError", APSKThemeColors.caretError), ("selectionText", APSKThemeColors.selectionText),
        ]
    }

    /// Each fill role: its label, then the fills it must read on.
    private var fills: [(String, APSKThemePlatformColor, [APSKThemePlatformColor])] {
        [
            ("brandSecondary", APSKThemeColors.brandSecondaryLabel,
             [APSKThemeColors.brandSecondary, APSKThemeColors.brandSecondaryHovered, APSKThemeColors.brandSecondaryPressed]),
            ("brandAccent", APSKThemeColors.brandAccentLabel,
             [APSKThemeColors.brandAccent, APSKThemeColors.brandAccentHovered, APSKThemeColors.brandAccentPressed]),
            ("success", APSKThemeColors.successLabel,
             [APSKThemeColors.success, APSKThemeColors.successHovered, APSKThemeColors.successPressed]),
            ("warning", APSKThemeColors.warningLabel,
             [APSKThemeColors.warning, APSKThemeColors.warningHovered, APSKThemeColors.warningPressed]),
            ("danger", APSKThemeColors.dangerLabel,
             [APSKThemeColors.danger, APSKThemeColors.dangerHovered, APSKThemeColors.dangerPressed]),
            ("info", APSKThemeColors.infoLabel,
             [APSKThemeColors.info, APSKThemeColors.infoHovered, APSKThemeColors.infoPressed]),
            ("surfaceInverse", APSKThemeColors.surfaceInverseLabel,
             [APSKThemeColors.surfaceInverse, APSKThemeColors.surfaceInverseHovered, APSKThemeColors.surfaceInversePressed]),
        ]
    }

    // MARK: row 76: light and dark

    func testEveryFixedColorResolvesPerAppearance() {
        for (name, color) in fixedColors {
            let light = APSKThemeColors.srgbComponents(APSKThemeColors.resolved(color, dark: false))
            let dark = APSKThemeColors.srgbComponents(APSKThemeColors.resolved(color, dark: true))
            let differs = abs(light.red - dark.red) + abs(light.green - dark.green) + abs(light.blue - dark.blue) > 0.01
            XCTAssertTrue(differs, "\(name) resolves to the same color in light and dark")
        }
        // A known value from the generator: surfaceCanvas light and dark.
        let canvasLight = APSKThemeColors.srgbComponents(APSKThemeColors.resolved(APSKThemeColors.surfaceCanvas, dark: false))
        let canvasDark = APSKThemeColors.srgbComponents(APSKThemeColors.resolved(APSKThemeColors.surfaceCanvas, dark: true))
        XCTAssertEqual(canvasLight.red, 0.9927, accuracy: 0.002)
        XCTAssertEqual(canvasDark.red, 0.0218, accuracy: 0.002)
    }

    func testSystemAccentRolesFollowThePlatformAccentWithoutABrand() {
        APSKRuntime.clearBrandTint()
        #if canImport(UIKit)
        let accent = UIColor.tintColor
        #else
        let accent = NSColor.controlAccentColor
        #endif
        XCTAssertTrue(APSKThemeColors.caret.isEqual(accent))
        XCTAssertTrue(APSKThemeColors.controlAccent.isEqual(accent))
        XCTAssertNil(APSKThemeColors.selectionBackground, "the system accent keeps the person's own highlight color")
        XCTAssertNil(ControlAccent.color(explicit: nil), "controls keep the system accent")
    }

    // MARK: row 74: contrast

    func testEveryFillLabelReachesFourPointFiveToOneInLightAndDark() {
        for dark in [false, true] {
            for (name, label, backgrounds) in fills {
                for (index, background) in backgrounds.enumerated() {
                    let ratio = APSKThemeColors.contrastRatio(
                        APSKThemeColors.resolved(label, dark: dark),
                        APSKThemeColors.resolved(background, dark: dark)
                    )
                    XCTAssertGreaterThanOrEqual(ratio, 4.5,
                        "\(name)Label on \(["fill", "hovered", "pressed"][index]) is \(ratio):1 in \(dark ? "dark" : "light")")
                }
            }
        }
    }

    func testContrastMathMatchesWCAG() {
        let white = APSKThemeColors.srgb(1, 1, 1, 1)
        let black = APSKThemeColors.srgb(0, 0, 0, 1)
        XCTAssertEqual(APSKThemeColors.contrastRatio(white, black), 21, accuracy: 0.01)
        // #767676 on white is the classic 4.54:1.
        let gray = APSKThemeColors.srgb(118.0 / 255, 118.0 / 255, 118.0 / 255, 1)
        XCTAssertEqual(APSKThemeColors.contrastRatio(gray, white), 4.54, accuracy: 0.01)
    }

    // MARK: runtime brand tint

    func testBrandTintReachesCaretAccentSelectionAndLabel() {
        APSKRuntime.setBrandTint(red: 0.9, green: 0.75, blue: 0.1, alpha: 1)
        let caret = APSKThemeColors.srgbComponents(APSKThemeColors.resolved(APSKThemeColors.caret, dark: false))
        XCTAssertEqual(caret.red, 0.9, accuracy: 0.01)
        XCTAssertEqual(caret.blue, 0.1, accuracy: 0.01)
        let accent = APSKThemeColors.srgbComponents(APSKThemeColors.resolved(APSKThemeColors.controlAccent, dark: true))
        XCTAssertEqual(accent.green, 0.75, accuracy: 0.01)
        XCTAssertNotNil(ControlAccent.color(explicit: nil))

        let selection = try? XCTUnwrap(APSKThemeColors.selectionBackground)
        XCTAssertNotNil(selection, "a brand tint gives the selection a brand background")
        if let selection {
            for dark in [false, true] {
                let ratio = APSKThemeColors.contrastRatio(
                    APSKThemeColors.resolved(APSKThemeColors.selectionText, dark: dark),
                    APSKThemeColors.resolved(selection, dark: dark)
                )
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "selected text on the brand selection in \(dark ? "dark" : "light")")
            }
        }

        // A light brand gets a black label, which reads at 4.5:1 or more.
        let label = APSKThemeColors.resolved(APSKThemeColors.brandPrimaryLabel, dark: false)
        XCTAssertGreaterThanOrEqual(APSKThemeColors.contrastRatio(label, APSKThemeColors.resolved(APSKThemeColors.brandPrimary, dark: false)), 4.5)

        APSKRuntime.clearBrandTint()
        XCTAssertNil(APSKThemeColors.selectionBackground)
    }

    func testExplicitTintWinsOverTheBrandAccent() {
        APSKRuntime.setBrandTint(red: 0.1, green: 0.2, blue: 0.8, alpha: 1)
        let explicit = APSKThemeColors.srgb(0.8, 0.1, 0.1, 1)
        XCTAssertTrue(ControlAccent.color(explicit: explicit) === explicit)
    }

    /// Mount reads stored colors: without a brand a field and a control get
    /// nothing added, and a tint change is seen by the next mount.
    func testMountColorsAreStoredOncePerTintAndAddNothingWithoutABrand() {
        APSKRuntime.clearBrandTint()
        XCTAssertNil(APSKThemeMountColors.current.controlAccentTint, "no tint on controls")
        XCTAssertNil(APSKThemeMountColors.current.caretTint, "no tint on fields")
        XCTAssertFalse(TextEntryTheme.needsFocusProbe(invalid: false), "a plain field mounts no probe view")
        XCTAssertTrue(TextEntryTheme.needsFocusProbe(invalid: true), "an invalid field draws the error caret")

        APSKRuntime.setBrandTint(red: 0.1, green: 0.3, blue: 0.9, alpha: 1)
        let first = APSKThemeMountColors.current
        XCTAssertNotNil(first.controlAccentTint)
        XCTAssertTrue(first.caret === APSKThemeMountColors.current.caret, "the second read is the stored color")
        XCTAssertTrue(APSKThemeColors.brandPrimaryPressed === APSKThemeColors.brandPrimaryPressed, "tint states are mixed once")
        XCTAssertTrue(TextEntryTheme.needsFocusProbe(invalid: false))

        let firstPressed = APSKThemeColors.brandPrimaryPressed
        APSKRuntime.setBrandTint(red: 0.1, green: 0.3, blue: 0.9, alpha: 1)
        XCTAssertTrue(APSKThemeColors.brandPrimaryPressed === firstPressed, "setting the same tint again keeps the stored mixes")

        APSKRuntime.setBrandTint(red: 0.8, green: 0.2, blue: 0.1, alpha: 1)
        XCTAssertFalse(first.caret === APSKThemeMountColors.current.caret, "a new tint is picked up")
        XCTAssertFalse(APSKThemeColors.brandPrimaryPressed === firstPressed, "a new tint is mixed again")
    }

    #if canImport(AppKit) && !canImport(UIKit)
    /// A window's field editors are shared by its fields. With no brand, a
    /// plain field after an invalid one, and a plain field after the
    /// invalid one has left the window, draw the theme caret (the system
    /// accent), as every field did when each carried its own probe.
    func testAPlainFieldAfterAnInvalidOneDrawsTheThemeCaret() throws {
        APSKRuntime.clearBrandTint()
        for secure in [false, true] {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 240), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            let content = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
            window.contentView = content
            let invalidField = makeField(secure: secure, invalid: true)
            invalidField.frame = NSRect(x: 0, y: 0, width: 240, height: 100)
            let plainField = makeField(secure: secure, invalid: false)
            plainField.frame = NSRect(x: 0, y: 120, width: 240, height: 100)
            content.addSubview(invalidField)
            content.addSubview(plainField)
            content.layoutSubtreeIfNeeded()
            settle()

            XCTAssertTrue(window.makeFirstResponder(findView(NSTextField.self, in: invalidField)))
            settle()
            let invalidEditor = try XCTUnwrap(window.firstResponder as? NSTextView)
            assertSameColor(invalidEditor.insertionPointColor, APSKThemeColors.caretError, "invalid field (secure: \(secure))")

            XCTAssertTrue(window.makeFirstResponder(findView(NSTextField.self, in: plainField)))
            settle()
            let plainEditor = try XCTUnwrap(window.firstResponder as? NSTextView)
            assertSameColor(plainEditor.insertionPointColor, NSColor.controlAccentColor, "plain field after an invalid one (secure: \(secure))")

            XCTAssertTrue(window.makeFirstResponder(findView(NSTextField.self, in: invalidField)))
            settle()
            invalidField.removeFromSuperview()
            settle()
            XCTAssertTrue(window.makeFirstResponder(findView(NSTextField.self, in: plainField)))
            settle()
            let laterEditor = try XCTUnwrap(window.firstResponder as? NSTextView)
            assertSameColor(laterEditor.insertionPointColor, NSColor.controlAccentColor, "plain field after the invalid one left (secure: \(secure))")
            window.close()
        }
    }

    /// An app's own text view in a window with themed fields keeps the
    /// caret the app gave it.
    func testAnAppsOwnTextViewKeepsItsCaretBesideAThemedField() throws {
        APSKRuntime.clearBrandTint()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 240), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
        window.contentView = content
        let invalidField = makeField(secure: false, invalid: true)
        invalidField.frame = NSRect(x: 0, y: 0, width: 240, height: 100)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 120, width: 240, height: 100))
        let appTextView = NSTextView(frame: scroll.bounds)
        appTextView.insertionPointColor = .systemGreen
        scroll.documentView = appTextView
        content.addSubview(invalidField)
        content.addSubview(scroll)
        content.layoutSubtreeIfNeeded()
        settle()

        XCTAssertTrue(window.makeFirstResponder(findView(NSTextField.self, in: invalidField)))
        settle()
        XCTAssertTrue(window.makeFirstResponder(appTextView))
        settle()
        assertSameColor(appTextView.insertionPointColor, .systemGreen, "the app's own caret stays")
        window.close()
    }

    /// An app's own SwiftUI TextField shares the window's field editor with
    /// kit fields; after a kit field themed the editor, the app field shows
    /// the colors SwiftUI gives it (its own `.tint`, else the accent).
    func testAnAppsOwnSwiftUIFieldKeepsItsColorsAfterAKitField() throws {
        for (brand, invalid, green) in [(false, true, true), (true, false, true), (true, false, false)] {
            if brand { APSKRuntime.setBrandTint(red: 0.9, green: 0.1, blue: 0.6, alpha: 1) } else { APSKRuntime.clearBrandTint() }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 360), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            let content = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 360))
            window.contentView = content
            let kitField = makeField(secure: false, invalid: invalid)
            kitField.frame = NSRect(x: 0, y: 0, width: 240, height: 100)
            let appField = NSHostingView(rootView: AppOwnField(green: green))
            appField.frame = NSRect(x: 0, y: 140, width: 240, height: 60)
            content.addSubview(kitField)
            content.addSubview(appField)
            content.layoutSubtreeIfNeeded()
            settle()

            XCTAssertTrue(window.makeFirstResponder(findView(NSTextField.self, in: kitField)))
            settle()
            XCTAssertTrue(window.makeFirstResponder(findView(NSTextField.self, in: appField)))
            settle()
            let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
            let expected: NSColor = green ? .systemGreen : .controlAccentColor
            assertSameColor(editor.insertionPointColor, expected, "app field (brand: \(brand), green: \(green))")
            window.close()
        }
        APSKRuntime.clearBrandTint()
    }

    private struct AppOwnField: View {
        @State var text = "abc"
        let green: Bool

        var body: some View {
            if green {
                TextField("", text: $text).tint(.green)
            } else {
                TextField("", text: $text)
            }
        }
    }

    private func makeField(secure: Bool, invalid: Bool) -> NSView {
        if secure {
            let overrides = SecureFieldOverrides()
            overrides.invalid = invalid ? true : nil
            return SecureFieldFacade.makeSecureField(placeholder: "", initialText: "abc", overrides: overrides, actionToken: 0)
        }
        let overrides = TextFieldOverrides()
        overrides.invalid = invalid ? true : nil
        return TextFieldFacade.makeTextField(placeholder: "", initialText: "abc", overrides: overrides, actionToken: 0)
    }

    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
    }
    #endif

    func testALightAccentGetsADarkerSwitchTrackSoTheWhiteKnobStaysVisible() {
        let white = APSKThemeColors.srgb(1, 1, 1, 1)
        let pale = APSKThemeColors.srgb(0.576, 0.773, 0.992, 1) // #93c5fd
        let track = ControlAccent.trackReachingKnobContrast(pale)
        XCTAssertGreaterThanOrEqual(APSKThemeColors.contrastRatio(white, track), 3, "the white knob reaches 3:1 on the on track")
        let deep = APSKThemeColors.srgb(0.1, 0.3, 0.7, 1)
        let deepTrack = ControlAccent.trackReachingKnobContrast(deep)
        XCTAssertEqual(APSKThemeColors.contrastRatio(deepTrack, deep), 1, accuracy: 0.001, "a deep track is kept as it is")
    }

    func testARuntimeBrandTintsHoverAndPressedAwayFromItsLabel() {
        defer { APSKRuntime.clearBrandTint() }
        for (red, green, blue) in [(0.1, 0.3, 0.9), (0.96, 0.88, 0.31), (0.58, 0.77, 0.99)] {
            APSKRuntime.setBrandTint(red: red, green: green, blue: blue, alpha: 1)
            for dark in [false, true] {
                let fill = APSKThemeColors.resolved(APSKThemeColors.brandPrimary, dark: dark)
                let label = APSKThemeColors.resolved(APSKThemeColors.brandPrimaryLabel, dark: dark)
                let hovered = APSKThemeColors.resolved(APSKThemeColors.brandPrimaryHovered, dark: dark)
                let pressed = APSKThemeColors.resolved(APSKThemeColors.brandPrimaryPressed, dark: dark)
                let rest = APSKThemeColors.contrastRatio(label, fill)
                XCTAssertGreaterThanOrEqual(rest, 4.5)
                XCTAssertGreaterThanOrEqual(APSKThemeColors.contrastRatio(label, hovered), rest - 0.001)
                XCTAssertGreaterThanOrEqual(APSKThemeColors.contrastRatio(label, pressed), APSKThemeColors.contrastRatio(label, hovered) - 0.001)
            }
        }
    }

    #if os(macOS)
    // MARK: rows 21/73 and 42 on macOS: the caret really takes the color

    private func findView<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for child in view.subviews { if let match = findView(type, in: child) { return match } }
        return nil
    }

    /// Hosts `view` in an off-screen window (never ordered in), focuses its
    /// text control, and returns the focused text view.
    private func focusedTextView(_ view: NSView) throws -> NSTextView {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Light, so the comparisons below resolve the expected colors the
        // same way (SwiftUI hands AppKit a color resolved for the window).
        window.appearance = NSAppearance(named: .aqua)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        window.contentView = container
        view.frame = container.bounds
        container.addSubview(view)
        container.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        if let field = findView(NSTextField.self, in: view) {
            XCTAssertTrue(window.makeFirstResponder(field))
        } else {
            let textView = try XCTUnwrap(findView(NSTextView.self, in: view))
            XCTAssertTrue(window.makeFirstResponder(textView))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        return try XCTUnwrap(window.firstResponder as? NSTextView)
    }

    private func assertSameColor(_ actual: NSColor?, _ expected: NSColor, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let actual else { return XCTFail("\(message): no color", file: file, line: line) }
        let one = APSKThemeColors.srgbComponents(APSKThemeColors.resolved(actual, dark: false))
        let two = APSKThemeColors.srgbComponents(APSKThemeColors.resolved(expected, dark: false))
        let distance = abs(one.red - two.red) + abs(one.green - two.green) + abs(one.blue - two.blue)
        XCTAssertLessThan(distance, 0.03, "\(message): \(one) is not \(two)", file: file, line: line)
    }

    func testEveryTextEntryControlDrawsTheBrandCaret() throws {
        APSKRuntime.setBrandTint(red: 0.85, green: 0.2, blue: 0.55, alpha: 1)
        let brand = APSKThemeColors.caret
        let controls: [(String, NSView)] = [
            ("TextField", TextFieldFacade.makeTextField(placeholder: "", initialText: "abc", overrides: TextFieldOverrides(), actionToken: 0)),
            ("SecureField", SecureFieldFacade.makeSecureField(placeholder: "", initialText: "abc", overrides: SecureFieldOverrides(), actionToken: 0)),
            ("SearchField", SearchFieldFacade.makeSearchField(placeholder: "", initialText: "abc", overrides: SearchFieldOverrides(), actionToken: 0)),
            ("TextEditor", TextEditorFacade.makeTextEditor(placeholder: "", initialText: "abc", overrides: TextEditorOverrides(), actionToken: 0)),
            ("TextArea", TextAreaFacade.makeTextArea(placeholder: "", initialText: "abc", overrides: TextAreaOverrides(), actionToken: 0)),
        ]
        for (name, control) in controls {
            let textView = try focusedTextView(control)
            assertSameColor(textView.insertionPointColor, brand, "\(name) caret")
            assertSameColor(textView.selectedTextAttributes[.backgroundColor] as? NSColor,
                            try XCTUnwrap(APSKThemeColors.selectionBackground), "\(name) selection background")
            assertSameColor(textView.selectedTextAttributes[.foregroundColor] as? NSColor,
                            APSKThemeColors.selectionText, "\(name) selected text")
        }
    }

    func testAnInvalidFieldDrawsTheErrorCaret() throws {
        let overrides = TextFieldOverrides()
        overrides.invalid = true
        let textView = try focusedTextView(TextFieldFacade.makeTextField(placeholder: "", initialText: "abc", overrides: overrides, actionToken: 0))
        assertSameColor(textView.insertionPointColor, APSKThemeColors.caretError, "invalid TextField caret")

        let secure = SecureFieldOverrides()
        secure.invalid = true
        let secureView = try focusedTextView(SecureFieldFacade.makeSecureField(placeholder: "", initialText: "abc", overrides: secure, actionToken: 0))
        assertSameColor(secureView.insertionPointColor, APSKThemeColors.caretError, "invalid SecureField caret")
    }

    func testWithoutABrandTheSystemHighlightStays() throws {
        APSKRuntime.clearBrandTint()
        let textView = try focusedTextView(SecureFieldFacade.makeSecureField(placeholder: "", initialText: "abc", overrides: SecureFieldOverrides(), actionToken: 0))
        let background = textView.selectedTextAttributes[.backgroundColor] as? NSColor
        XCTAssertFalse(background === APSKThemeColors.selectionText, "no brand selection is installed")
        assertSameColor(textView.insertionPointColor, NSColor.controlAccentColor, "SecureField caret is the system accent")
    }
    #endif
}
