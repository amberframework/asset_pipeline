// APSKEffect — the native half of the effect seam (`UI::Effect` in Crystal).
//
// Every effect, in this package or in a package that depends on it, is a
// class that adopts `APSKEffect` and is attached to a control's `CALayer`
// through `APSKEffectHost`. The Crystal effect type calls the effect's own
// `@_cdecl` attach entry point, so a new effect needs no renderer change.
//
// This folder imports only Foundation and QuartzCore, so the same code
// builds for macOS and iOS. The platform pieces (the layer behind a view and
// the Reduce Motion setting) live in `../EffectsPlatform.swift`.
//
// Threading: every member is used on the main thread.

import Foundation
import QuartzCore

/// A control state an effect can react to. The raw values are shared with
/// Crystal (`UI::Effect` state hooks), so they never change order.
@objc public enum APSKEffectState: Int32 {
    case rest = 0
    case hover = 1
    case pressed = 2
    case focus = 3
    case disabled = 4
    case pending = 5
    case busy = 6
    case success = 7
    case error = 8
    case revert = 9
}

/// One visual effect attached to one layer.
///
/// An effect adds its own sublayers and animations in `attach(to:)` and
/// removes all of them in `detach()`. Its motion runs on Core Animation's
/// render server; an effect that needs a per-frame callback is declared
/// `runs_on :main_thread` in Crystal and starts its Swift file with
/// `// apsk-effect-runs-on: main_thread`.
public protocol APSKEffect: AnyObject {
    /// Adds the effect to `layer`, the layer behind the rendered control.
    /// Read `APSKEffectEnvironment.isReduceMotionOn` here to pick the
    /// effect's Reduce Motion form.
    func attach(to layer: CALayer)

    /// Removes every sublayer and animation the effect added.
    func detach()

    /// Moves the effect to the look it has in `state`. Called inside the
    /// control's own Core Animation transaction, so it adds no commit.
    func apply(state: APSKEffectState)

    /// Called when the person turns Reduce Motion on or off while the effect
    /// is attached. The default detaches the effect and attaches it again,
    /// so it picks its new form in `attach(to:)`.
    func reduceMotionDidChange(on layer: CALayer)
}

extension APSKEffect {
    public func apply(state: APSKEffectState) {}

    public func reduceMotionDidChange(on layer: CALayer) {
        detach()
        attach(to: layer)
    }
}
