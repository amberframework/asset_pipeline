// KeyboardShortcutTests: the key and modifiers a styled (SwiftUI facade)
// button binds with `.keyboardShortcut`, from the key equivalent and mask
// `UI::View#keyboard_shortcut` sends in ButtonOverrides. No window opens.

import SwiftUI
import XCTest
@testable import AssetPipelineSwiftKit

final class KeyboardShortcutTests: XCTestCase {
    func testOneCharacterBecomesThatKey() {
        XCTAssertEqual(APSKKeyModifiers.keyEquivalent("w")?.character, "w")
    }

    func testNamedKeysMatchSwiftUIsOwn() {
        XCTAssertEqual(APSKKeyModifiers.keyEquivalent("\r")?.character, KeyEquivalent.return.character)
        XCTAssertEqual(APSKKeyModifiers.keyEquivalent("\u{1B}")?.character, KeyEquivalent.escape.character)
        XCTAssertEqual(APSKKeyModifiers.keyEquivalent("\t")?.character, KeyEquivalent.tab.character)
        XCTAssertEqual(APSKKeyModifiers.keyEquivalent(" ")?.character, KeyEquivalent.space.character)
        XCTAssertEqual(APSKKeyModifiers.keyEquivalent("\u{8}")?.character, KeyEquivalent.delete.character)
    }

    func testNoKeyAndLongerTextBindNothing() {
        XCTAssertNil(APSKKeyModifiers.keyEquivalent(nil))
        XCTAssertNil(APSKKeyModifiers.keyEquivalent(""))
        XCTAssertNil(APSKKeyModifiers.keyEquivalent("up"))
    }

    func testModifierMaskBecomesEventModifiers() {
        XCTAssertEqual(APSKKeyModifiers.eventModifiers(nil), [])
        XCTAssertEqual(APSKKeyModifiers.eventModifiers(NSNumber(value: 0.0)), [])
        XCTAssertEqual(APSKKeyModifiers.eventModifiers(NSNumber(value: Double(1 << 20))), [.command])
        let all = Double((1 << 17) | (1 << 18) | (1 << 19) | (1 << 20))
        XCTAssertEqual(APSKKeyModifiers.eventModifiers(NSNumber(value: all)), [.shift, .control, .option, .command])
    }

    func testStyledButtonWithShortcutBuilds() {
        let overrides = ButtonOverrides()
        overrides.cornerRadius = NSNumber(value: 8.0)
        overrides.keyEquivalent = "\r"
        overrides.keyEquivalentModifierMask = NSNumber(value: Double(1 << 20))
        let view = ButtonFacade.makeReactiveButton(label: "Save", overrides: overrides, actionToken: 0, outState: nil)
        XCTAssertNotNil(view)
    }
}
