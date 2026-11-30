// StateCarriers — what Crystal's reactive mutators (`apsk_label_set_text`,
// `apsk_button_set_label`, `apsk_button_set_disabled`,
// `apsk_toggle_set_value`) need from a control's state, whichever native
// backing the control has: the SwiftUI facades' states (ReactiveState.swift,
// ValueStorage.swift) or, on macOS, the plain AppKit controls of phase 3 of
// the view-layer plan (AppKitLeaves/).

import Foundation

/// A label state whose text Crystal can set.
public protocol APSKTextCarrier: AnyObject {
    func apskSetText(_ text: String)
}

/// A button state Crystal can retitle and disable.
public protocol APSKButtonStateCarrier: AnyObject {
    func apskSetLabel(_ label: String)
    func apskSetDisabled(_ isDisabled: Bool)
}

/// A toggle state Crystal can set without firing the toggle's callback.
public protocol APSKToggleValueCarrier: AnyObject {
    func apskSetValueProgrammatically(_ isOn: Bool)
}

extension APSKLabelState: APSKTextCarrier {
    public func apskSetText(_ newText: String) {
        if text != newText { text = newText }
    }
}

extension APSKButtonState: APSKButtonStateCarrier {
    public func apskSetLabel(_ newLabel: String) {
        if label != newLabel { label = newLabel }
    }

    public func apskSetDisabled(_ newValue: Bool) {
        isDisabled = newValue
    }
}

extension BoolStorage: APSKToggleValueCarrier {
    func apskSetValueProgrammatically(_ isOn: Bool) {
        setProgrammatically(isOn)
    }
}
