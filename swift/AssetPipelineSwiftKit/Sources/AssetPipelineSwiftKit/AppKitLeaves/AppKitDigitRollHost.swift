// AppKitDigitRollHost — lets the digit roll (`Effects/DigitRoll.swift`)
// draw over an AppKit text field: the AppKit label and the AppKit
// stepper's value.
//
// While the roll is attached the field keeps its text (VoiceOver reads it,
// layout measures it) but draws it in a clear color; the roll draws the
// same characters in the field's font and color, in the field's title
// rectangle. Whoever sets the field's text calls
// `apskDigitRollTextDidChange()` afterwards (the label's state and the
// stepper do), and the roll moves the characters that changed.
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
    var observations: [NSKeyValueObservation] = []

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
        let font = self.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let color = digitRollHosting.savedTextColor ?? textColor ?? .labelColor
        var resolved = color.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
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

    public func digitRollShowsOwnText(_ shows: Bool) {
        let hosting = digitRollHosting
        if shows {
            if let saved = hosting.savedTextColor { textColor = saved }
            hosting.savedTextColor = nil
        } else if hosting.savedTextColor == nil {
            hosting.savedTextColor = textColor ?? .labelColor
            textColor = .clear
        }
    }

    public func digitRollObserveChanges(_ handler: @escaping () -> Void) -> AnyObject {
        let hosting = digitRollHosting
        let key = UUID()
        hosting.handlers[key] = handler
        if hosting.observations.isEmpty {
            hosting.observations = [
                observe(\.frame, options: [.new]) { [weak hosting] _, _ in hosting?.notify() },
                observe(\.effectiveAppearance, options: [.new]) { [weak hosting] _, _ in hosting?.notify() },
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
#endif
