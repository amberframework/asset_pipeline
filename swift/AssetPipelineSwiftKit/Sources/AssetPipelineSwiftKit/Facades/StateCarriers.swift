// StateCarriers — what Crystal's reactive mutators (`apsk_label_set_text`,
// `apsk_button_set_label`, `apsk_button_set_disabled`,
// `apsk_toggle_set_value`) need from a control's state, whichever native
// backing the control has: the SwiftUI facades' states (ReactiveState.swift,
// ValueStorage.swift) or, on macOS, the plain AppKit controls of phase 3 of
// the view-layer plan (AppKitLeaves/).
//
// It also holds the observer list that sends a control's state to the
// effects attached to it (`APSKEffectStateObservers`, effect seam F2b).

import Foundation
import QuartzCore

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

/// A slider state whose value Crystal can set without firing its callback
/// (the SwiftUI slider's storage, or on macOS the expressive slider's state,
/// C6c row 62).
public protocol APSKSliderValueCarrier: AnyObject {
    func apskSetSliderValueProgrammatically(_ value: Double)
}

extension DoubleStorage: APSKSliderValueCarrier {
    func apskSetSliderValueProgrammatically(_ value: Double) {
        setProgrammatically(value)
    }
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

// MARK: - Effect state observers (effect seam, F2b)

/// The observer list behind one control: the layers whose effects follow
/// the control's state, and the parts of that state the control itself
/// reports (pressed, focus, disabled, its action phase). Hover comes from
/// each layer's own tracking area (`EffectsPlatform.swift`).
///
/// Each change is sent at once, on the main thread, inside the control's own
/// Core Animation transaction, so an effect's change commits with the
/// control's and adds no commit. A control with no effect has an empty list,
/// and a change costs one check.
public final class APSKEffectStateObservers {
    /// The layers that observe this control (weak: a layer goes away with
    /// its view).
    private let layers = NSHashTable<CALayer>.weakObjects()
    public private(set) var isPressed = false
    public private(set) var isFocused = false
    public private(set) var isDisabled = false
    public private(set) var actionPhase: APSKEffectActionPhase = .idle

    public init() {}

    /// Whether any layer observes the control; false costs one check.
    public var hasObservers: Bool { layers.anyObject != nil }

    /// The number of layers observing the control.
    public var observerCount: Int { layers.allObjects.count }

    /// Adds `layer` to the list and sends it the control's state now, so its
    /// effects start in the control's current look.
    public func add(_ layer: CALayer) {
        layers.add(layer)
        push(to: layer)
    }

    public func setPressed(_ pressed: Bool) {
        guard pressed != isPressed else { return }
        isPressed = pressed
        broadcast()
    }

    public func setFocused(_ focused: Bool) {
        guard focused != isFocused else { return }
        isFocused = focused
        broadcast()
    }

    public func setDisabled(_ disabled: Bool) {
        guard disabled != isDisabled else { return }
        isDisabled = disabled
        broadcast()
    }

    public func setActionPhase(_ phase: APSKEffectActionPhase) {
        guard phase != actionPhase else { return }
        actionPhase = phase
        broadcast()
    }

    /// A value control is moving back to its old value after a failure.
    public func sendRevert() {
        guard hasObservers else { return }
        for layer in layers.allObjects {
            APSKEffectHost.sendRevert(on: layer)
        }
    }

    private func broadcast() {
        guard hasObservers else { return }
        for layer in layers.allObjects {
            push(to: layer)
        }
    }

    private func push(to layer: CALayer) {
        APSKEffectHost.updateControlState(on: layer) { state in
            state.isPressed = isPressed
            state.isFocused = isFocused
            state.isDisabled = isDisabled
            state.actionPhase = actionPhase
        }
    }
}

extension APSKEffectActionPhase {
    init(_ phase: APSKActionPhaseKind) {
        self = APSKEffectActionPhase(rawValue: phase.rawValue) ?? .idle
    }
}

/// Makes the effects on `layerPointer` follow the control behind
/// `viewPointer`: hover from a tracking area on the view (macOS), and,
/// when `stateHandle` is a control state that runs the action contract,
/// pressed, focus, disabled and the action phase. Crystal calls it once per
/// mount, after it attached the view's effects. Main thread only.
@_cdecl("apsk_effect_observe_control")
public func apskEffectObserveControl(
    _ viewPointer: UnsafeMutableRawPointer,
    _ layerPointer: UnsafeMutableRawPointer,
    _ stateHandle: UnsafeMutableRawPointer?
) {
    let layer = APSKEffectHost.layer(from: layerPointer)
    APSKEffectPlatform.trackHover(viewPointer: viewPointer, layer: layer)
    guard let stateHandle else { return }
    let object = Unmanaged<AnyObject>.fromOpaque(stateHandle).takeUnretainedValue()
    if let carrier = object as? APSKActionPhaseCarrier {
        carrier.actionPhase.effectStates.add(layer)
    }
}

/// The state the effects on the layer were last sent (an `APSKEffectState`
/// raw value). Main thread only; used by specs and probes.
@_cdecl("apsk_effect_delivered_state")
public func apskEffectDeliveredState(_ layerPointer: UnsafeMutableRawPointer) -> Int32 {
    APSKEffectHost.deliveredState(on: APSKEffectHost.layer(from: layerPointer)).rawValue
}
