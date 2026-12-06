// AppKitDigitRollHost — lets the digit roll (`Effects/DigitRoll.swift`)
// draw over an AppKit text field: the AppKit label. (The AppKit stepper's
// value is its own host, `APSKStepperValueView` in AppKitStepper.swift.)
//
// While the roll is attached the field keeps its text (VoiceOver reads it,
// layout measures it) but draws it in a clear color; the roll draws the
// same characters in the field's font and color, in the field's title
// rectangle. The field measures its text with the equal-width digits the
// roll draws, so its box is the rolled text's box and stays put while a
// number changes digit for digit; the AppKit label then takes such text
// with no layout and no drawing (`APSKWrappingLabelField`), and only the
// roll's layers change. Whoever sets the field's text calls
// `apskDigitRollTextDidChange()` afterwards (the label's state does), and
// the roll moves the characters that changed.
//
// The roll draws one line. A strikethrough is not drawn while it is
// attached.

#if os(macOS)
import AppKit
import CoreText
import Foundation

/// The observers and saved color of one field that carries a digit roll.
final class APSKDigitRollFieldHosting {
    var handlers: [UUID: () -> Void] = [:]
    var savedTextColor: NSColor?
    /// The field's font before the roll gave its digits equal widths, and
    /// the equal-width font the roll set (a font the app sets later stays).
    var savedFont: NSFont?
    var tabularFont: NSFont?
    /// Whether every ASCII digit has one advance in `tabularFont`, read
    /// when the font goes in: a font with no equal-width digits keeps
    /// proportional ones even with the feature asked for.
    var digitsShareOneAdvance = false
    var observations: [NSKeyValueObservation] = []
    /// The last style handed to the roll, and what it was built from. The
    /// roll asks for the style on every text change; a label in a list
    /// rolls on every tap, and resolving its color for the appearance each
    /// time was a sixth of the roll's main-thread cost.
    var lastStyle: APSKDigitRollTextStyle?
    var lastStyleInputs: APSKDigitRollStyleInputs?
    /// Set when the field moved or its appearance changed (the observers
    /// below): the next style is built from all its inputs. A text change
    /// alone checks only the font, color, alignment and size (AppKit posts
    /// no frame change for `setFrameSize(_:)` or `sizeToFit()`).
    var styleNeedsRebuild = true

    func notify() {
        for handler in handlers.values { handler() }
    }
}

/// Ends one observer's registration when released.
final class APSKDigitRollObservationToken {
    private let release: () -> Void

    init(release: @escaping () -> Void) {
        self.release = release
    }

    deinit {
        release()
    }
}

/// What a field's roll style is built from: the same inputs give the same
/// style. The font and color compare by identity (a new object builds the
/// style again), the appearance by name: a view hands out a new appearance
/// object for the same look.
struct APSKDigitRollStyleInputs: Equatable {
    let font: ObjectIdentifier?
    let color: ObjectIdentifier
    let appearance: NSAppearance.Name
    let bounds: NSRect
    let alignment: NSTextAlignment
    let direction: NSUserInterfaceLayoutDirection

    /// These inputs with the field at `bounds`.
    func with(bounds newBounds: NSRect) -> APSKDigitRollStyleInputs {
        APSKDigitRollStyleInputs(font: font, color: color, appearance: appearance, bounds: newBounds,
                                 alignment: alignment, direction: direction)
    }
}

private var digitRollHostingKey: UInt8 = 0

extension NSTextField: APSKDigitRollTextHost {
    private var digitRollHosting: APSKDigitRollFieldHosting {
        if let existing = objc_getAssociatedObject(self, &digitRollHostingKey) as? APSKDigitRollFieldHosting {
            return existing
        }
        let created = APSKDigitRollFieldHosting()
        objc_setAssociatedObject(self, &digitRollHostingKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return created
    }

    /// Tells an attached digit roll that the text changed. Call it after
    /// setting `stringValue`; it does nothing when no roll is attached.
    public func apskDigitRollTextDidChange() {
        (objc_getAssociatedObject(self, &digitRollHostingKey) as? APSKDigitRollFieldHosting)?.notify()
    }

    public var digitRollText: String { stringValue }

    public func digitRollTextStyle() -> APSKDigitRollTextStyle {
        let hosting = digitRollHosting
        let color = hosting.savedTextColor ?? textColor ?? .labelColor
        if !hosting.styleNeedsRebuild, let last = hosting.lastStyle, let inputs = hosting.lastStyleInputs,
           inputs.font == self.font.map(ObjectIdentifier.init), inputs.color == ObjectIdentifier(color),
           inputs.alignment == self.alignment, inputs.bounds.size == bounds.size {
            return last
        }
        hosting.styleNeedsRebuild = false
        let appearance = effectiveAppearance
        let inputs = APSKDigitRollStyleInputs(
            font: self.font.map(ObjectIdentifier.init), color: ObjectIdentifier(color),
            appearance: appearance.name, bounds: bounds, alignment: self.alignment,
            direction: userInterfaceLayoutDirection)
        if let last = hosting.lastStyle, let lastInputs = hosting.lastStyleInputs {
            if lastInputs == inputs { return last }
            // Only the field's size changed (its text grew or shrank in a
            // row): the color and font stand, only the text's box moves.
            if lastInputs.with(bounds: inputs.bounds) == inputs {
                var moved = last
                moved.textRect = cell?.titleRect(forBounds: bounds) ?? bounds
                hosting.lastStyle = moved
                hosting.lastStyleInputs = inputs
                return moved
            }
        }
        let style = buildDigitRollTextStyle(color: color, appearance: appearance)
        hosting.lastStyle = style
        hosting.lastStyleInputs = inputs
        return style
    }

    private func buildDigitRollTextStyle(color: NSColor, appearance: NSAppearance) -> APSKDigitRollTextStyle {
        let font = self.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        var resolved = CGColor(gray: 0, alpha: 1)
        appearance.performAsCurrentDrawingAppearance {
            resolved = color.cgColor
        }
        let rect = cell?.titleRect(forBounds: bounds) ?? bounds
        let alignment: APSKDigitRollAlignment
        switch self.alignment {
        case .center: alignment = .center
        case .right: alignment = userInterfaceLayoutDirection == .rightToLeft ? .leading : .trailing
        default: alignment = userInterfaceLayoutDirection == .rightToLeft ? .trailing : .leading
        }
        return APSKDigitRollTextStyle(font: font as CTFont, color: resolved, textRect: rect, alignment: alignment)
    }

    /// Whether an attached roll draws this field's text (the field's own
    /// text is clear).
    var apskDigitRollOwnsText: Bool {
        (objc_getAssociatedObject(self, &digitRollHostingKey) as? APSKDigitRollFieldHosting)?.savedTextColor != nil
    }

    /// Whether the roll draws this field's text and the field measures it in
    /// the roll's equal-width digits (`digitRollShowsOwnText(false)` put that
    /// font in, and its ten digits share one advance), so text that changes
    /// digit for digit keeps its typeset width; kerning beside a digit can
    /// move it by a fraction of a point, which the roll does not draw.
    var apskDigitRollMeasuresEqualWidthDigits: Bool {
        guard let hosting = objc_getAssociatedObject(self, &digitRollHostingKey) as? APSKDigitRollFieldHosting,
              hosting.savedTextColor != nil, hosting.digitsShareOneAdvance, let tabular = hosting.tabularFont else { return false }
        return font == tabular
    }

    public func digitRollShowsOwnText(_ shows: Bool) {
        let hosting = digitRollHosting
        if shows {
            if let saved = hosting.savedTextColor { textColor = saved }
            hosting.savedTextColor = nil
            if let saved = hosting.savedFont, let tabular = hosting.tabularFont, font == tabular { font = saved }
            hosting.savedFont = nil
            hosting.tabularFont = nil
            hosting.digitsShareOneAdvance = false
        } else if hosting.savedTextColor == nil {
            hosting.savedTextColor = textColor ?? .labelColor
            textColor = .clear
            if let current = font {
                let tabular = APSKDigitRollLayer.tabularDigits(current as CTFont) as NSFont
                hosting.savedFont = current
                hosting.tabularFont = tabular
                let advances = "0123456789".map { APSKDigitRollLayer.outline(of: $0, font: tabular as CTFont).advance }
                hosting.digitsShareOneAdvance = (advances.max() ?? 0) - (advances.min() ?? 0) < 0.01
                font = tabular
            }
        }
    }

    public func digitRollObserveChanges(_ handler: @escaping () -> Void) -> AnyObject {
        let hosting = digitRollHosting
        let key = UUID()
        hosting.handlers[key] = handler
        if hosting.observations.isEmpty {
            hosting.observations = [
                observe(\.frame, options: [.new]) { [weak hosting] _, _ in
                    hosting?.styleNeedsRebuild = true
                    hosting?.notify()
                },
                observe(\.effectiveAppearance, options: [.new]) { [weak hosting] _, _ in
                    hosting?.styleNeedsRebuild = true
                    hosting?.notify()
                },
            ]
        }
        return APSKDigitRollObservationToken { [weak hosting] in
            guard let hosting else { return }
            hosting.handlers[key] = nil
            if hosting.handlers.isEmpty {
                hosting.observations.forEach { $0.invalidate() }
                hosting.observations = []
            }
        }
    }
}

/// How many characters of the digit roll on *view* are moving (specs): the
/// roll's character layers holding an animation. *view* is an AppKit label
/// carrying `UI::Effects::DigitRoll` or an AppKit stepper; -1 when it has no
/// roll. Main thread only.
@_cdecl("apsk_digit_roll_moving_character_count")
public func apskDigitRollMovingCharacterCount(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    // The rolls a patch started begin before the coming commit; count them
    // as that frame will show them.
    APSKDigitRollEffect.startPendingRolls()
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    let rollLayer: APSKDigitRollLayer?
    if let stepper = view as? APSKAppKitStepperView {
        rollLayer = stepper.roll.rollLayer
    } else if let layer = view.layer,
              let effect = APSKEffectHost.effect(named: APSKDigitRollEffect.effectName, on: layer) as? APSKDigitRollEffect {
        rollLayer = effect.rollLayer
    } else {
        rollLayer = nil
    }
    guard let rollLayer else { return -1 }
    let moving = (rollLayer.sublayers ?? []).filter { !($0.animationKeys() ?? []).isEmpty }
    return Int32(moving.count)
}
#endif
