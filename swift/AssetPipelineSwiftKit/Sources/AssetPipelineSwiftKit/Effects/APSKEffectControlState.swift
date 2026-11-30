// APSKEffectControlState — what a control is doing right now, as the
// effects attached to it see it, resolved to the one `APSKEffectState` they
// are sent (design guide, section 1.1).
//
// A control is in one resting state, plus focus on top. The sources are:
//
//   hover      the pointer over the control's view (an `NSTrackingArea` on
//              macOS, `EffectsPlatform.swift`)
//   pressed    the pointer down on the control (the AppKit controls' own
//              mouse-down)
//   focus      the keyboard focus on the control
//   disabled   the app disabled the control
//   phase      the action contract (`ActionPhase.swift`): pending, busy,
//              success, error
//
// When several hold at once, the state sent is the first that holds of:
// disabled, busy, pending, success and error (each until the next press),
// pressed, focus, hover, rest. A press on a control that shows its outcome
// starts the next action, so effects see it. Revert is not a resting state: it is sent once when a
// value control moves back after a failure, followed by the state that then
// holds (error).
//
// This file is Foundation only, like the rest of `Effects/`.

import Foundation

/// The phase of a control's action, as effects see it. Mirrors
/// `APSKActionPhaseKind`, which lives with the SwiftUI facades.
public enum APSKEffectActionPhase: Int32 {
    case idle = 0
    case pending = 1
    case busy = 2
    case success = 3
    case error = 4
}

/// The flags that make up a control's state, and the one state they
/// resolve to.
public struct APSKEffectControlState: Equatable {
    public var isHovered = false
    public var isPressed = false
    public var isFocused = false
    public var isDisabled = false
    public var actionPhase: APSKEffectActionPhase = .idle

    public init() {}

    /// The state effects are sent for these flags (precedence in the file
    /// header).
    public var resolvedState: APSKEffectState {
        if isDisabled { return .disabled }
        switch actionPhase {
        case .busy: return .busy
        case .pending: return .pending
        case .success:
            // A press during the success hold starts the next action.
            if !isPressed { return .success }
        case .error:
            // The error clears on the next press (design guide, 2.1).
            if !isPressed { return .error }
        case .idle:
            break
        }
        if isPressed { return .pressed }
        if isFocused { return .focus }
        if isHovered { return .hover }
        return .rest
    }
}
