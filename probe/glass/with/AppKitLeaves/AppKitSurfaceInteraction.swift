// AppKitSurfaceInteraction.swift — the AppKit entry points of a view's
// hover, press and preview looks (`Effects/APSKSurfaceInteraction.swift`),
// and the mouse-down relay that tells a SwiftUI-hosted control's look it is
// pressed.
//
// The AppKit button, the drawn, machined and expressive switches and the
// expressive slider report their own press to their effects, so the relay
// leaves them alone. A control hosted in SwiftUI (a button with a corner radius, a
// picker, a facade toggle) does not, so one local event monitor for the app,
// made when the first look attaches, sees each left mouse-down before it is
// dispatched, finds the nearest view under the pointer that carries a look,
// and marks it pressed. The pressed face therefore shows in the same pass as
// the mouse-down. The monitor passes every event on untouched.
//
// The press ends at whichever comes first:
//   - the mouse-up the monitor sees;
//   - a check that finds the primary button up. The first runs on the main
//     queue right after the mouse-down is dispatched; while the button is
//     still held it runs again every 50 ms, and only while a relayed press
//     lasts. A nested tracking loop (a picker's menu, a control's own
//     tracking) takes the mouse-up, so the monitor never sees it, but the
//     main queue still runs in the tracking run loop mode;
//   - a menu starting to track, or the window resigning key.
// Dragging out of the view's bounds shows it at rest; dragging back in shows
// the press again, as an AppKit button does.

#if os(macOS)
import AppKit
import QuartzCore

/// What the relay hears, from the monitor, the notifications or a spec.
enum APSKSurfaceInteractionRelayEvent {
    /// A left mouse-down on `hit` (the deepest view under the pointer).
    case mouseDown(hit: NSView?)
    /// The pointer dragged to `locationInWindow` with the button held.
    case dragged(locationInWindow: CGPoint)
    case mouseUp
    /// A check that releases the press when the primary button is up.
    case buttonCheck(isPrimaryButtonDown: Bool)
    case menuTrackingBegan
    case windowResignedKey
}

enum APSKSurfaceInteractionRelay {
    private(set) static weak var pressed: APSKSurfaceInteraction?
    private(set) static weak var pressedHost: NSView?
    private static var monitor: Any?
    private static var listOfObservers: [NSObjectProtocol] = []
    private static var isCheckScheduled = false
    static let buttonCheckInterval: TimeInterval = 0.05

    static func startIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { event in
            switch event.type {
            case .leftMouseDown:
                receive(.mouseDown(hit: hitView(for: event)))
            case .leftMouseDragged:
                receive(.dragged(locationInWindow: event.locationInWindow))
            default:
                receive(.mouseUp)
            }
            return event
        }
        let center = NotificationCenter.default
        listOfObservers = [
            center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { _ in
                receive(.menuTrackingBegan)
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { _ in
                receive(.windowResignedKey)
            },
        ]
    }

    private static func hitView(for event: NSEvent) -> NSView? {
        guard let content = event.window?.contentView else { return nil }
        let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        return content.hitTest(point)
    }

    /// Whether `view` reports its own press to its effects, so the relay
    /// leaves the controls inside it alone.
    static func reportsOwnPress(_ view: NSView) -> Bool {
        view is APSKAppKitButton || view is APSKDrawnSwitch || view is APSKMachinedSwitch || view is APSKExpressiveSwitch || view is APSKExpressiveSlider
    }

    /// The nearest view from `hit` up that carries a look, and the look;
    /// nil when there is none, or when a control on the way reports its own
    /// press.
    static func target(from hit: NSView?) -> (host: NSView, interaction: APSKSurfaceInteraction)? {
        var view = hit
        while let each = view {
            if reportsOwnPress(each) { return nil }
            if let layer = each.layer,
               let interaction = APSKEffectHost.effect(named: APSKSurfaceInteraction.effectName, on: layer) as? APSKSurfaceInteraction {
                return (each, interaction)
            }
            view = each.superview
        }
        return nil
    }

    static func receive(_ event: APSKSurfaceInteractionRelayEvent) {
        switch event {
        case .mouseDown(let hit):
            release()
            guard let found = target(from: hit) else { return }
            pressed = found.interaction
            pressedHost = found.host
            found.interaction.setRelayPressed(true)
            scheduleButtonCheck(after: 0)
        case .dragged(let location):
            guard let interaction = pressed, let host = pressedHost else { return }
            interaction.setRelayPressed(isInside(host, locationInWindow: location))
        case .buttonCheck(let isPrimaryButtonDown):
            if !isPrimaryButtonDown { release() }
        case .mouseUp, .menuTrackingBegan, .windowResignedKey:
            release()
        }
    }

    /// Whether a point in window coordinates lies inside `host`.
    static func isInside(_ host: NSView, locationInWindow: CGPoint) -> Bool {
        host.bounds.contains(host.convert(locationInWindow, from: nil))
    }

    /// Ends the relayed press, if any.
    static func release() {
        pressed?.setRelayPressed(false)
        pressed = nil
        pressedHost = nil
    }

    /// Checks the primary button after *delay* (0: right after the current
    /// event is handled), and again every `buttonCheckInterval` while a
    /// relayed press lasts.
    private static func scheduleButtonCheck(after delay: TimeInterval) {
        guard !isCheckScheduled else { return }
        isCheckScheduled = true
        let check = {
            isCheckScheduled = false
            guard pressed != nil else { return }
            receive(.buttonCheck(isPrimaryButtonDown: NSEvent.pressedMouseButtons & 1 != 0))
            if pressed != nil { scheduleButtonCheck(after: buttonCheckInterval) }
        }
        if delay <= 0 {
            DispatchQueue.main.async(execute: check)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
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

/// New inputs for the look already on the layer, set in place: its faces,
/// layers and any press under way stay. Returns 0 when the layer carries no
/// look (the caller attaches one). Main thread only.
@_cdecl("apsk_surface_interaction_update")
public func apskSurfaceInteractionUpdate(_ layerPointer: UnsafeMutableRawPointer, _ feedback: Int32,
                                         _ previewState: Int32, _ isDisabled: Int32) -> Int32 {
    dispatchPrecondition(condition: .onQueue(.main))
    guard let interaction = apskSurfaceInteraction(on: layerPointer) else { return 0 }
    let preview = APSKSurfaceInteraction.Phase(rawValue: previewState)
    interaction.update(feedback: APSKSurfaceInteraction.Feedback(rawValue: feedback) ?? .none,
                       previewPhase: preview == .rest ? nil : preview,
                       isDisabled: isDisabled != 0)
    return 1
}

/// Sends the relay one event, as the monitor and the notifications do, for
/// specs: *kind* 0 a mouse-down on *view* (the deepest view hit), 1 a drag
/// to (*x*, *y*) in window coordinates, 2 a mouse-up, 3 a button check that
/// finds the button up, 4 a menu starting to track, 5 the window resigning
/// key. Main thread only.
@_cdecl("apsk_surface_interaction_relay_receive")
public func apskSurfaceInteractionRelayReceive(_ kind: Int32, _ viewPointer: UnsafeMutableRawPointer?, _ x: Double, _ y: Double) {
    dispatchPrecondition(condition: .onQueue(.main))
    switch kind {
    case 0:
        let view = viewPointer.map { Unmanaged<NSView>.fromOpaque($0).takeUnretainedValue() }
        APSKSurfaceInteractionRelay.receive(.mouseDown(hit: view))
    case 1: APSKSurfaceInteractionRelay.receive(.dragged(locationInWindow: CGPoint(x: x, y: y)))
    case 2: APSKSurfaceInteractionRelay.receive(.mouseUp)
    case 3: APSKSurfaceInteractionRelay.receive(.buttonCheck(isPrimaryButtonDown: false))
    case 4: APSKSurfaceInteractionRelay.receive(.menuTrackingBegan)
    case 5: APSKSurfaceInteractionRelay.receive(.windowResignedKey)
    default: break
    }
}

/// Takes the look off the layer and shows its resting face. Main thread only.
@_cdecl("apsk_surface_interaction_detach")
public func apskSurfaceInteractionDetach(_ layerPointer: UnsafeMutableRawPointer) {
    dispatchPrecondition(condition: .onQueue(.main))
    APSKEffectHost.detach(named: APSKSurfaceInteraction.effectName, from: APSKEffectHost.layer(from: layerPointer))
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

/// What the look shows now, for specs: fills *values* with 8 numbers —
/// the phase, the face shown, the content offset in points down, the tint
/// alpha (0 when hidden), 1 or 0 for the edge bar, the focus ring and the
/// lift shadow, and 1 or 0 for a press the relay holds. Returns 0 when the layer carries no look. Main thread
/// only.
@_cdecl("apsk_surface_interaction_probe")
public func apskSurfaceInteractionProbe(_ layerPointer: UnsafeMutableRawPointer, _ values: UnsafeMutablePointer<Double>) -> Int32 {
    dispatchPrecondition(condition: .onQueue(.main))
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
    values[7] = interaction.isRelayPressed ? 1 : 0
    return 1
}

/// 1 when the given face's container shows on the layer. Specs use it.
@_cdecl("apsk_surface_face_is_shown")
public func apskSurfaceFaceIsShown(_ layerPointer: UnsafeMutableRawPointer, _ rawFace: Int32) -> Int32 {
    dispatchPrecondition(condition: .onQueue(.main))
    let layer = APSKEffectHost.layer(from: layerPointer)
    guard let face = APSKSurfaceStyle.Face(rawValue: rawFace),
          let style = APSKSurfaceStyle.style(on: layer, face: face, creating: false) else { return 0 }
    return style.surface.isHidden ? 0 : 1
}
#endif
