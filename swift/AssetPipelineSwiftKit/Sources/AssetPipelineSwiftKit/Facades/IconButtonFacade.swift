// IconButtonFacade — SwiftUI Button(action:) with an SF Symbol label.
//
// The reactive entry hands Crystal an `APSKButtonState`, whose action
// phase (ActionPhase.swift) gives an icon button with an `action:` the same
// pending, busy, success and error looks as `UI::Button`.

import SwiftUI
import Foundation

@objc(APSKIconButtonFacade)
public class IconButtonFacade: NSObject {
    @objc public static func makeIconButton(
        icon: String,
        overrides: IconButtonOverrides,
        actionToken: UInt64
    ) -> APSKPlatformView {
        return makeReactiveIconButton(
            icon: icon, overrides: overrides, actionToken: actionToken, outState: nil
        )
    }

    /// `outState` receives a +1 retained `APSKButtonState`; Crystal drops it
    /// with `apsk_state_release`.
    @objc public static func makeReactiveIconButton(
        icon: String,
        overrides: IconButtonOverrides,
        actionToken: UInt64,
        outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    ) -> APSKPlatformView {
        let state = APSKButtonState(isDisabled: overrides.disabled?.boolValue ?? false)
        if let outState = outState {
            outState.pointee = Unmanaged.passRetained(state).toOpaque()
        }
        return HostingHelpers.host(
            APSKIconButtonHost(
                icon: icon, overrides: overrides, actionToken: actionToken,
                actionPhase: state.actionPhase
            )
        )
    }
}

private struct APSKIconButtonHost: View {
    let icon: String
    let overrides: IconButtonOverrides
    let actionToken: UInt64
    @ObservedObject var actionPhase: APSKActionPhaseState

    var body: some View {
        let action: () -> Void = { [actionToken, actionPhase] in
            guard actionPhase.begin() else { return }
            CallbackBridge.fire(token: actionToken, value: 0)
        }
        let size = CGFloat(overrides.iconSize?.doubleValue ?? 24.0)

        var content: AnyView
        if let lbl = overrides.label, !lbl.isEmpty {
            content = AnyView(Button(action: action) {
                APSKPhasedLabel(actionPhase) { Label(lbl, systemImage: icon) }
            })
        } else {
            content = AnyView(Button(action: action) {
                APSKPhasedLabel(actionPhase) {
                    Image(systemName: icon).font(.system(size: size))
                }
            })
        }

        if let disabled = overrides.disabled, disabled.boolValue {
            content = AnyView(content.disabled(true))
        }

        content = CommonModifiers.apply(content, overrides: overrides)
        // An icon-only button falls back to its symbol name ("square.and.arrow.up"
        // reads as "square and arrow up"), so it is never nameless while busy.
        let name = overrides.apskAccessibilityLabel
            ?? ((overrides.label?.isEmpty == false) ? overrides.label : nil)
            ?? icon.replacingOccurrences(of: ".", with: " ")
        return AnyView(content.apskActionPhase(actionPhase, name: name))
    }
}
