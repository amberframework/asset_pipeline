// APSKEffectHost — keeps the effects attached to each layer, and the shared
// `@_cdecl` entry points Crystal calls for every effect.
//
// The effects on a layer live in an `APSKEffectStack` stored on the layer as
// an associated object, so they live exactly as long as the layer and
// Crystal has nothing to release. Attaching an effect under a name the layer
// already holds detaches the old one first, so a repeated render pass leaves
// one effect, not two.

import Foundation
import QuartzCore

/// The effects attached to one layer, in the order they were attached.
public final class APSKEffectStack {
    private struct Entry {
        let effectName: String
        let effect: APSKEffect
    }

    public private(set) weak var layer: CALayer?
    private var entries: [Entry] = []
    /// What the control behind the layer is doing (hover, pressed, focus,
    /// disabled, its action phase), and the state its effects were last sent.
    public private(set) var controlState = APSKEffectControlState()
    public private(set) var deliveredState: APSKEffectState = .rest

    init(layer: CALayer) {
        self.layer = layer
    }

    deinit {
        for entry in entries {
            entry.effect.detach()
        }
    }

    /// The names of the attached effects, in attach order.
    public var effectNames: [String] { entries.map(\.effectName) }

    func attach(_ effect: APSKEffect, named effectName: String, to layer: CALayer) {
        if let index = entries.firstIndex(where: { $0.effectName == effectName }) {
            entries[index].effect.detach()
            entries[index] = Entry(effectName: effectName, effect: effect)
        } else {
            entries.append(Entry(effectName: effectName, effect: effect))
        }
        effect.attach(to: layer)
        // An effect attached to a control that is already busy, disabled or
        // hovered starts in that look.
        if deliveredState != .rest { effect.apply(state: deliveredState) }
    }

    func detach(named effectName: String) {
        guard let index = entries.firstIndex(where: { $0.effectName == effectName }) else { return }
        entries.remove(at: index).effect.detach()
    }

    func detachAll() {
        let detached = entries
        entries.removeAll()
        for entry in detached {
            entry.effect.detach()
        }
    }

    func effect(named effectName: String) -> APSKEffect? {
        entries.first(where: { $0.effectName == effectName })?.effect
    }

    /// Sends `state` to every effect on the layer, inside the caller's Core
    /// Animation transaction (the control's own change), so it adds no commit.
    func apply(state: APSKEffectState) {
        deliveredState = state
        APSKEffectStateAudit.deliver(state, to: entries.map(\.effect), on: layer)
    }

    /// Changes the control's flags and sends the state they now resolve to,
    /// when it differs from the one last sent.
    func updateControlState(_ change: (inout APSKEffectControlState) -> Void) {
        change(&controlState)
        let resolved = controlState.resolvedState
        if resolved != deliveredState { apply(state: resolved) }
    }

    /// A value control moved back after a failure: sends `revert` once, then
    /// the state the flags resolve to (error).
    func sendRevert() {
        apply(state: .revert)
        apply(state: controlState.resolvedState)
    }

    func reduceMotionDidChange() {
        guard let layer else { return }
        for entry in entries {
            entry.effect.reduceMotionDidChange(on: layer)
        }
    }
}

/// Attaches, finds and detaches the effects on a layer. Main thread only.
public enum APSKEffectHost {
    private static var stackKey: UInt8 = 0
    private static let liveStacks = NSHashTable<APSKEffectStack>.weakObjects()

    /// Attaches `effect` to `layer` under `effectName` (the effect's
    /// `data-ap-effect` name), replacing any effect already attached under
    /// that name.
    public static func attach(_ effect: APSKEffect, named effectName: String, to layer: CALayer) {
        APSKEffectEnvironment.startObservingReduceMotion()
        stack(for: layer, creating: true)?.attach(effect, named: effectName, to: layer)
    }

    /// Detaches the effect attached to `layer` under `effectName`, if any.
    public static func detach(named effectName: String, from layer: CALayer) {
        stack(for: layer, creating: false)?.detach(named: effectName)
    }

    /// Detaches every effect attached to `layer`.
    public static func detachAll(from layer: CALayer) {
        stack(for: layer, creating: false)?.detachAll()
    }

    /// The effect attached to `layer` under `effectName`, if any.
    public static func effect(named effectName: String, on layer: CALayer) -> APSKEffect? {
        stack(for: layer, creating: false)?.effect(named: effectName)
    }

    /// The names of the effects attached to `layer`, in attach order.
    public static func effectNames(on layer: CALayer) -> [String] {
        stack(for: layer, creating: false)?.effectNames ?? []
    }

    /// Sends `state` to every effect attached to `layer`.
    public static func apply(state: APSKEffectState, to layer: CALayer) {
        stack(for: layer, creating: false)?.apply(state: state)
    }

    /// Changes the flags of the control behind `layer` (hover, pressed,
    /// focus, disabled, action phase); its effects are sent the state the
    /// flags now resolve to. A layer with no effects keeps no state.
    public static func updateControlState(on layer: CALayer, _ change: (inout APSKEffectControlState) -> Void) {
        stack(for: layer, creating: false)?.updateControlState(change)
    }

    /// The flags of the control behind `layer` (hover, pressed, focus,
    /// disabled, action phase); all clear for a layer with no effects.
    public static func controlState(on layer: CALayer) -> APSKEffectControlState {
        stack(for: layer, creating: false)?.controlState ?? APSKEffectControlState()
    }

    /// Sends `revert`, then the resolved state, to the effects on `layer`.
    public static func sendRevert(on layer: CALayer) {
        stack(for: layer, creating: false)?.sendRevert()
    }

    /// The state the effects on `layer` were last sent; `rest` for a layer
    /// with no effects. Main thread only; used by specs and probes.
    public static func deliveredState(on layer: CALayer) -> APSKEffectState {
        stack(for: layer, creating: false)?.deliveredState ?? .rest
    }

    /// Tells every attached effect, on every layer, that Reduce Motion
    /// changed.
    static func reduceMotionDidChange() {
        for stack in liveStacks.allObjects {
            stack.reduceMotionDidChange()
        }
    }

    /// The layer behind an opaque `CALayer *` pointer from Crystal.
    public static func layer(from pointer: UnsafeMutableRawPointer) -> CALayer {
        Unmanaged<CALayer>.fromOpaque(pointer).takeUnretainedValue()
    }

    private static func stack(for layer: CALayer, creating: Bool) -> APSKEffectStack? {
        if let existing = objc_getAssociatedObject(layer, &stackKey) as? APSKEffectStack {
            return existing
        }
        guard creating else { return nil }
        let created = APSKEffectStack(layer: layer)
        objc_setAssociatedObject(layer, &stackKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        liveStacks.add(created)
        return created
    }
}

/// Runs `block` on the main thread: at once when already there.
func apskEffectOnMain(_ block: @escaping () -> Void) {
    if Thread.isMainThread {
        block()
    } else {
        DispatchQueue.main.async(execute: block)
    }
}

// MARK: - @_cdecl entry points shared by every effect

/// How many effects are attached to the layer. Main thread only; used by
/// specs and probes.
@_cdecl("apsk_effect_count")
public func apskEffectCount(_ layerPointer: UnsafeMutableRawPointer) -> Int32 {
    Int32(APSKEffectHost.effectNames(on: APSKEffectHost.layer(from: layerPointer)).count)
}

/// 1 when an effect named `cName` is attached to the layer, 0 otherwise.
/// Main thread only; used by specs and probes.
@_cdecl("apsk_effect_is_attached")
public func apskEffectIsAttached(
    _ layerPointer: UnsafeMutableRawPointer,
    _ cName: UnsafePointer<CChar>
) -> Int32 {
    let effectName = String(cString: cName)
    let layer = APSKEffectHost.layer(from: layerPointer)
    return APSKEffectHost.effect(named: effectName, on: layer) == nil ? 0 : 1
}

/// Sends a control state (an `APSKEffectState` raw value) to every effect on
/// the layer: the app's own word on what the control shows. The next change
/// of the control's flags sends the state they resolve to. Callable from
/// any thread; the caller keeps the native view that owns the layer alive
/// until the call returns (Crystal does, through its `NativeView`), and the
/// hop to the main thread retains the layer from there.
@_cdecl("apsk_effect_apply_state")
public func apskEffectApplyState(_ layerPointer: UnsafeMutableRawPointer, _ rawState: Int32) {
    guard let state = APSKEffectState(rawValue: rawState) else { return }
    let layer = APSKEffectHost.layer(from: layerPointer)
    apskEffectOnMain { APSKEffectHost.apply(state: state, to: layer) }
}

/// Detaches every effect on the layer. Callable from any thread, under the
/// same lifetime rule as `apsk_effect_apply_state`.
@_cdecl("apsk_effect_detach_all")
public func apskEffectDetachAll(_ layerPointer: UnsafeMutableRawPointer) {
    let layer = APSKEffectHost.layer(from: layerPointer)
    apskEffectOnMain { APSKEffectHost.detachAll(from: layer) }
}
