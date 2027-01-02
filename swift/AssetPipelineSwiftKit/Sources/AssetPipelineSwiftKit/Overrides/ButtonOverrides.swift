// ButtonOverrides — per-Button overrides above the common ViewOverrides set.
//
// Field semantics:
//
//   role          : "default" | "primary" | "secondary" | "destructive" |
//                   "cancel". nil = "default". "destructive" maps to
//                   SwiftUI's ButtonRole.destructive (red emphasis);
//                   "cancel" maps to a semibold label per HIG.
//   style         : "default" | "prominent" | "tinted" | "bordered" |
//                   "borderless", as the app chose it. nil = the app chose
//                   none. `APSKButtonLook.resolve` turns style and role into
//                   the look that is drawn.
//   fontWeight    : raw Font.Weight intvalue (regular = 0, ultraLight = -3,
//                   bold = 4, heavy = 5, black = 6). nil = .regular.
//   disabled      : NSNumber bool. nil = enabled (SwiftUI default).
//   symbolName    : SF Symbol leading-glyph name; nil = no symbol.

import Foundation

@objc(APSKButtonOverrides)
public class ButtonOverrides: ViewOverrides {
    @objc public var fontWeight: NSNumber? = nil
    @objc public var role: String? = nil
    @objc public var style: String? = nil
    @objc public var disabled: NSNumber? = nil
    @objc public var symbolName: String? = nil
    /// The key that presses the button (`UI::View#keyboard_shortcut`): the
    /// character it types, "\r" for Return and "\u{1B}" for Escape.
    @objc public var keyEquivalent: String? = nil
    /// The modifier flags held with `keyEquivalent`, numbered as
    /// `NSEvent.ModifierFlags` numbers them.
    @objc public var keyEquivalentModifierMask: NSNumber? = nil

    @objc public override init() { super.init() }
}
