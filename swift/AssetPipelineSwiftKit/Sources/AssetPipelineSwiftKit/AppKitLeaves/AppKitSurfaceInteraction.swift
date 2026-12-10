// AppKitSurfaceInteraction.swift — the AppKit entry points of a view's
// hover, press and preview looks (`Effects/APSKSurfaceInteraction.swift`),
// and the mouse-down relay that tells a SwiftUI-hosted control's look it is
// pressed.
//
// The AppKit button, switch and slider report their own press to their
// effects. A control hosted in SwiftUI (a button with a corner radius, a
// picker, a facade toggle) does not, so one local event monitor for the app,
// made when the first interaction attaches, sees each left mouse-down before
// it is dispatched, finds the nearest view under the pointer that carries an
// interaction, and marks it pressed until the mouse-up. The pressed face
// therefore shows in the same pass as the mouse-down; the monitor passes
// every event on untouched.

#if os(macOS)
import AppKit
import QuartzCore

enum APSKSurfaceInteractionRelay {
    private static weak var pressed: APSKSurfaceInteraction?
    private static var monitor: Any?

    static func startIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { event in
            if event.type == .leftMouseDown {
                press(at: event)
            } else {
                pressed?.setRelayPressed(false)
                pressed = nil
            }
            return event
        }
    }

    private static func press(at event: NSEvent) {
        pressed?.setRelayPressed(false)
        pressed = nil
        guard let content = event.window?.contentView else { return }
        let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        var view = content.hitTest(point)
        while let each = view {
            if let layer = each.layer,
               let interaction = APSKEffectHost.effect(named: APSKSurfaceInteraction.effectName, on: layer) as? APSKSurfaceInteraction {
                pressed = interaction
                interaction.setRelayPressed(true)
                return
            }
            view = each.superview
        }
    }
}

private func apskSurfaceInteraction(on layerPointer: UnsafeMutableRawPointer) -> APSKSurfaceInteraction? {
    let layer = APSKEffectHost.layer(from: layerPointer)
    return APSKEffectHost.effect(named: APSKSurfaceInteraction.effectName, on: layer) as? APSKSurfaceInteraction
}

/// Attaches the hover, press and preview look to the layer that holds the
/// view's surface faces. *feedback* and *previewState* are the raw values of
/// `UI::InteractionFeedback` and `UI::PreviewState`. A second call replaces
/// the first. The caller then has the layer follow the control
/// (`apsk_effect_observe_control`). Main thread only.
@_cdecl("apsk_surface_interaction_attach")
public func apskSurfaceInteractionAttach(_ layerPointer: UnsafeMutableRawPointer, _ feedback: Int32,
                                         _ previewState: Int32, _ isDisabled: Int32) {
    dispatchPrecondition(condition: .onQueue(.main))
    let preview = APSKSurfaceInteraction.Phase(rawValue: previewState)
    let interaction = APSKSurfaceInteraction(
        feedback: APSKSurfaceInteraction.Feedback(rawValue: feedback) ?? .none,
        previewPhase: preview == .rest ? nil : preview,
        isDisabled: isDisabled != 0
    )
    APSKSurfaceInteractionRelay.startIfNeeded()
    APSKEffectHost.attach(interaction, named: APSKSurfaceInteraction.effectName, to: APSKEffectHost.layer(from: layerPointer))
}

/// Takes the look off the layer and shows its resting face. Main thread only.
@_cdecl("apsk_surface_interaction_detach")
public func apskSurfaceInteractionDetach(_ layerPointer: UnsafeMutableRawPointer) {
    dispatchPrecondition(condition: .onQueue(.main))
    APSKEffectHost.detach(named: APSKSurfaceInteraction.effectName, from: APSKEffectHost.layer(from: layerPointer))
}

/// The app enabled or disabled the control: a disabled one rests. Main
/// thread only.
@_cdecl("apsk_surface_interaction_set_disabled")
public func apskSurfaceInteractionSetDisabled(_ layerPointer: UnsafeMutableRawPointer, _ isDisabled: Int32) {
    dispatchPrecondition(condition: .onQueue(.main))
    apskSurfaceInteraction(on: layerPointer)?.isDisabled = isDisabled != 0
}

/// Sets the pointer flags the look follows, as the tracking area and the
/// relay do. Specs use it in place of a real pointer. Main thread only.
@_cdecl("apsk_surface_interaction_simulate")
public func apskSurfaceInteractionSimulate(_ layerPointer: UnsafeMutableRawPointer, _ isHovered: Int32, _ isPressed: Int32) {
    dispatchPrecondition(condition: .onQueue(.main))
    let layer = APSKEffectHost.layer(from: layerPointer)
    APSKEffectHost.updateControlState(on: layer) { $0.isHovered = isHovered != 0 }
    apskSurfaceInteraction(on: layerPointer)?.setRelayPressed(isPressed != 0)
    apskSurfaceInteraction(on: layerPointer)?.refresh()
}

/// What the look shows now, for specs: fills *values* with 7 numbers —
/// the phase, the face shown, the content offset in points down, the tint
/// alpha (0 when hidden), and 1 or 0 for the edge bar, the focus ring and
/// the lift shadow. Returns 0 when the layer carries no look. Main thread
/// only.
@_cdecl("apsk_surface_interaction_probe")
public func apskSurfaceInteractionProbe(_ layerPointer: UnsafeMutableRawPointer, _ values: UnsafeMutablePointer<Double>) -> Int32 {
    guard let interaction = apskSurfaceInteraction(on: layerPointer) else { return 0 }
    values[0] = Double(interaction.shownPhase.rawValue)
    values[1] = Double(interaction.shownFace.rawValue)
    values[2] = Double(interaction.contentOffset)
    if let tint = interaction.tint, !tint.isHidden {
        values[3] = Double(tint.backgroundColor?.alpha ?? 0)
    } else {
        values[3] = 0
    }
    values[4] = interaction.edgeBar.map { $0.isHidden ? 0 : 1 } ?? 0
    values[5] = interaction.focusRing.map { $0.isHidden ? 0 : 1 } ?? 0
    values[6] = interaction.liftShadow.map { $0.isHidden ? 0 : 1 } ?? 0
    return 1
}

/// 1 when the given face's container shows on the layer. Specs use it.
@_cdecl("apsk_surface_face_is_shown")
public func apskSurfaceFaceIsShown(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32) -> Int32 {
    let layer = APSKEffectHost.layer(from: layerPointer)
    guard let face = APSKSurfaceStyle.Face(rawValue: rawFace),
          let style = APSKSurfaceStyle.style(on: layer, face: face, creating: false) else { return 0 }
    return style.surface.isHidden ? 0 : 1
}
#endif
