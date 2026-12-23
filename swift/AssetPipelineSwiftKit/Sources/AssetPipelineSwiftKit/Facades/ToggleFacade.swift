// ToggleFacade — SwiftUI Toggle(isOn:) bridge.
//
// Phase 3 Remediation 4: `makeReactiveToggle` writes the underlying
// `BoolStorage` pointer through `outState` so Crystal can mutate
// `storage.value` later via `apsk_toggle_set_value` (programmatic isOn).
//
// Phase 3 Remediation 10: on iOS the Toggle is now rendered through a
// UIViewRepresentable wrapping a UIKit `UISwitch` instead of a SwiftUI
// `Toggle(isOn:)`. R9 evidence + R10 baseline reproduction proved that
// `XCUIElement.tap()` against the AX switch element produced by a
// SwiftUI `Toggle(isOn:)` (hosted via UIHostingController-in-
// UIViewRepresentable) does NOT flip the binding — the tap reaches the
// AX layer but routes through an accessibility-activate path SwiftUI's
// `Toggle(isOn:)` value-bound internals do not pick up. Coordinate taps
// flipped the same Toggle (R9 evidence), proving the Crystal/Swift
// callback chain is intact. `UISwitch` is the canonical Apple value-
// bound control with first-class XCUITest interop:
// `UISwitch.accessibilityActivate` translates directly to
// `setOn:!isOn animated:` and fires `UIControlEventValueChanged`, which
// drives the storage write + Crystal callback fire.
//
// macOS keeps the SwiftUI Toggle path — AppKit-side rendering and
// XCUITest tap routing differ; the BX3 bug is iOS-only.

import SwiftUI
import Foundation
#if canImport(UIKit)
import UIKit
#endif

@objc(APSKToggleFacade)
public class ToggleFacade: NSObject {
    /// The SwiftUI toggle style the facade draws for a `toggleStyle` override.
    enum SwiftUIStyle: Equatable {
        case automatic, button, `switch`, checkbox
    }

    /// The drawn and expressive switches are drawn by the AppKit toggle
    /// only; this fallback (an override they cannot draw, or iOS) and the
    /// "system" style show the system switch.
    static func swiftUIStyle(for name: String?) -> SwiftUIStyle {
        switch name {
        case "button": return .button
        // nil is UI::ToggleStyle::Switch, which Crystal sends as no override.
        case nil, "switch", "expressive", "system": return .switch
        case "checkbox": return .checkbox
        default: return .automatic
        }
    }

    @objc public static func makeToggle(
        label: String,
        isOn: Bool,
        overrides: ToggleOverrides,
        actionToken: UInt64
    ) -> APSKPlatformView {
        return makeReactiveToggle(
            label: label, isOn: isOn,
            overrides: overrides, actionToken: actionToken, outState: nil
        )
    }

    @objc public static func makeReactiveToggle(
        label: String,
        isOn: Bool,
        overrides: ToggleOverrides,
        actionToken: UInt64,
        outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    ) -> APSKPlatformView {
        let storage = BoolStorage(initial: isOn, token: actionToken)

        if let outState = outState {
            outState.pointee = Unmanaged.passRetained(storage).toOpaque()
        }

        return HostingHelpers.host(
            ToggleHost(
                label: label,
                storage: storage,
                overrides: overrides,
                actionToken: actionToken
            )
        )
    }
}

// On iOS the host wraps a UIKit `APSKToggleRepresentable` (UISwitch); a
// SwiftUI `Text(label)` is paired beside it via HStack so the visible
// label that SwiftUI's `Toggle(label:)` provided isn't lost.
//
// On macOS the historical SwiftUI Toggle path is preserved (BX3 is iOS-
// only; macOS BX2 already PASSES via SwiftUI Toggle + AppKit rendering).
private struct ToggleHost: View {
    private let theme = NativeTheme.current
    let label: String
    @ObservedObject var storage: BoolStorage
    let overrides: ToggleOverrides
    let actionToken: UInt64

    var body: some View {
        APSKToggleActionPhase(actionPhase: storage.actionPhase, name: overrides.apskAccessibilityLabel ?? label) { toggleBody }
    }

    private var toggleBody: AnyView {
        #if canImport(UIKit)
        // ----- iOS path: UIViewRepresentable wrapping UISwitch -----
        var content: AnyView = AnyView(
            HStack(spacing: 8) {
                if !label.isEmpty {
                    Text(label)
                }
                APSKToggleRepresentable(
                    storage: storage,
                    overrides: overrides,
                    actionToken: actionToken
                )
            }
        )

        if let disabled = overrides.disabled, disabled.boolValue {
            content = AnyView(content.disabled(true))
        }

        return CommonModifiers.apply(content, overrides: overrides)
        #else
        // ----- macOS path: original SwiftUI Toggle (BX3 is iOS-only) -----
        var content: AnyView = AnyView(
            Toggle(label, isOn: $storage.value)
                .onChange(of: storage.value) { newValue in
                    if storage.suppressNextFire {
                        storage.suppressNextFire = false
                        return
                    }
                    // One action at a time: a flip while the last one is
                    // pending or busy is put back without telling Crystal.
                    guard storage.actionPhase.begin() else {
                        storage.setProgrammatically(!newValue)
                        return
                    }
                    CallbackBridge.fire(
                        token: storage.token,
                        value: newValue ? 1.0 : 0.0
                    )
                }
                .contentShape(Rectangle())
        )

        switch ToggleFacade.swiftUIStyle(for: overrides.toggleStyle) {
        case .button: content = AnyView(content.toggleStyle(.button))
        case .switch:
            if let theme {
                content = AnyView(content.toggleStyle(NativeSwitch(theme: theme, tint: overrides.foregroundColor)))
            } else {
                content = AnyView(content.toggleStyle(.switch))
            }
        case .checkbox: content = AnyView(content.toggleStyle(.checkbox))
        case .automatic: break
        }
        // The on color: the view's tint_color, else the brand accent.
        content = content.apskControlAccent(explicit: overrides.foregroundColor)

        if let disabled = overrides.disabled, disabled.boolValue {
            content = AnyView(content.disabled(true))
        }

        return CommonModifiers.apply(content, overrides: overrides)
        #endif
    }
}

#if canImport(UIKit)
// APSKToggleRepresentable — wraps a UIKit `UISwitch` so XCUIElement.tap()
// routes through the canonical UIControl tap-handling that fires
// `UIControlEventValueChanged`. Crystal-side programmatic mutations
// (apsk_toggle_set_value) flow through the @ObservedObject storage and
// land in `updateUIView`, which mirrors the new value onto the UISwitch
// via `setOn:animated:false` — UIKit programmatic setters do NOT
// re-fire valueChanged, so there is no callback loop.
private struct APSKToggleRepresentable: UIViewRepresentable {
    @ObservedObject var storage: BoolStorage
    let overrides: ToggleOverrides
    let actionToken: UInt64

    func makeUIView(context: Context) -> UISwitch {
        let sw = UISwitch()
        sw.addTarget(context.coordinator,
                     action: #selector(Coordinator.valueChanged(_:)),
                     for: .valueChanged)
        sw.setOn(storage.value, animated: false)
        applyOverrides(to: sw)
        return sw
    }

    func updateUIView(_ sw: UISwitch, context: Context) {
        // Crystal-driven programmatic mutation: storage.value flipped,
        // SwiftUI re-evaluated body, updateUIView fires. Mirror onto
        // UISwitch without re-firing valueChanged (programmatic setOn
        // does not invoke target-action).
        if sw.isOn != storage.value {
            if context.environment.accessibilityReduceMotion {
                UIView.transition(with: sw, duration: AssetPipelineMotion.durationReducedMotion,
                                  options: [.transitionCrossDissolve, .beginFromCurrentState]) {
                    sw.setOn(storage.value, animated: false)
                }
            } else {
                UIView.animate(withDuration: AssetPipelineMotion.durationFast, delay: 0,
                               options: [.beginFromCurrentState, .allowUserInteraction]) {
                    sw.setOn(storage.value, animated: true)
                }
            }
        }
        // Re-apply overrides every update so accessibilityIdentifier /
        // accessibilityLabel / isEnabled / tints reflect the latest
        // override values (these can change post-mount on reactive paths).
        applyOverrides(to: sw)
        context.coordinator.storage = storage
        context.coordinator.actionToken = actionToken
    }

    private func applyOverrides(to sw: UISwitch) {
        // accessibilityIdentifier must be set DIRECTLY on the UISwitch —
        // XCUITest's `app.switches["…"]` lookup queries the AX
        // identifier on the focal switch element, not on outer modifiers.
        if let axId = overrides.accessibilityIdentifier, !axId.isEmpty {
            sw.accessibilityIdentifier = axId
        }
        if let axLabel = overrides.apskAccessibilityLabel, !axLabel.isEmpty {
            sw.accessibilityLabel = axLabel
        }
        if let disabled = overrides.disabled {
            sw.isEnabled = !disabled.boolValue
        } else {
            sw.isEnabled = true
        }
        // ViewOverrides exposes `backgroundColor` / `foregroundColor`; iOS
        // UISwitch maps the "on" tint to `onTintColor`. We reuse the
        // foregroundColor field as the tint hint (callers that want a
        // brand-tinted switch should set it via the existing populator
        // path). nil = system default tint.
        // The on color comes from ControlAccent: the view's tint_color
        // (`foregroundColor`), else the brand accent, else the system
        // default (nil). A light on color is darkened until the system's
        // white knob reaches 3:1 on it (ControlAccent.switchTrack), so the
        // knob stays visible on and off and keeps its system color.
        // The brand track is stored once per tint; only a view's own
        // tint_color is worked out here.
        if let explicit = overrides.foregroundColor {
            sw.onTintColor = ControlAccent.switchTrack(on: explicit)
        } else {
            sw.onTintColor = APSKThemeMountColors.current.controlAccentSwitchTrack
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(storage: storage, actionToken: actionToken)
    }

    final class Coordinator: NSObject {
        var storage: BoolStorage
        var actionToken: UInt64

        init(storage: BoolStorage, actionToken: UInt64) {
            self.storage = storage
            self.actionToken = actionToken
        }

        @objc func valueChanged(_ sender: UISwitch) {
            // User-initiated change (or XCUIElement.tap synthesizing
            // through UIControl). Update storage WITHOUT routing
            // through the SwiftUI-only `suppressNextFire` flag — that
            // flag was designed for the SwiftUI `.onChange` consumer
            // on the macOS path. The UIKit-wrapper path doesn't have a
            // SwiftUI onChange observer, so suppressNextFire is unused
            // here. The equality check in `updateUIView` is what
            // prevents the Crystal→storage→updateUIView→UISwitch.setOn
            // loop from re-firing this callback.
            guard storage.actionPhase.begin() else {
                sender.setOn(storage.value, animated: true)
                return
            }
            storage.value = sender.isOn
            CallbackBridge.fire(
                token: actionToken,
                value: sender.isOn ? 1.0 : 0.0
            )
        }
    }
}
#endif

/// A toggle running an action: a small spinner in a slot beside it while
/// busy (the slot is there in every phase, so the toggle keeps its size),
/// and the shared busy and error treatment (ActionPhase.swift). A toggle
/// without an action renders exactly as before.
private struct APSKToggleActionPhase<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ObservedObject var actionPhase: APSKActionPhaseState
    let name: String
    let content: Content

    init(actionPhase: APSKActionPhaseState, name: String, @ViewBuilder content: () -> Content) {
        self.actionPhase = actionPhase
        self.name = name
        self.content = content()
    }

    var body: some View {
        if actionPhase.runsActions {
            HStack(spacing: 6) {
                content
                APSKActionMark(phase: actionPhase.phase, reduced: reduced)
            }
            .apskActionPhase(actionPhase, name: name.isEmpty ? nil : name)
        } else {
            content
        }
    }
}
