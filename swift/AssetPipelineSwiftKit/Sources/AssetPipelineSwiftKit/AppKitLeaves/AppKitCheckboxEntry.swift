// AppKitCheckboxEntry — `UI::Checkbox` as a plain AppKit checkbox on macOS.
//
// A checkbox is a toggle with the checkbox style, so it mounts exactly the
// view `UI::Toggle` mounts for that style (AppKitToggle.swift): AppKit's
// `NSButton` checkbox, its title after the box, with the same press, focus,
// action-phase and accessibility behavior. With a SwiftUI checkbox in
// an `NSHostingView` per row, the 40-row lane screen's first mount took 148
// to 158 ms on m4-mini-01 against 56 to 60 ms for the press row (C1's
// first_mount A/B, row 10).
//
// The checkbox's overrides are the toggle's common ones; whatever the
// toggle's AppKit control cannot draw (a tint, background, padding,
// border, shadow, corner radius or frame) keeps the SwiftUI facade.

#if os(macOS)
import AppKit
import Foundation

extension ToggleOverrides {
    /// The toggle overrides a checkbox with *checkbox*'s overrides mounts
    /// with: the checkbox style plus every common override, so the toggle
    /// factory's `supports` sees all of them.
    convenience init(checkbox: CheckboxOverrides) {
        self.init()
        toggleStyle = "checkbox"
        backgroundColor = checkbox.backgroundColor
        foregroundColor = checkbox.foregroundColor
        cornerRadius = checkbox.cornerRadius
        paddingTop = checkbox.paddingTop
        paddingLeading = checkbox.paddingLeading
        paddingBottom = checkbox.paddingBottom
        paddingTrailing = checkbox.paddingTrailing
        borderWidth = checkbox.borderWidth
        borderColor = checkbox.borderColor
        shadowRadius = checkbox.shadowRadius
        shadowColor = checkbox.shadowColor
        shadowOffsetX = checkbox.shadowOffsetX
        shadowOffsetY = checkbox.shadowOffsetY
        opacity = checkbox.opacity
        hidden = checkbox.hidden
        minWidth = checkbox.minWidth
        minHeight = checkbox.minHeight
        maxWidth = checkbox.maxWidth
        maxHeight = checkbox.maxHeight
        accessibilityIdentifier = checkbox.accessibilityIdentifier
        apskAccessibilityLabel = checkbox.apskAccessibilityLabel
    }
}

/// Builds a `UI::Checkbox`: the AppKit checkbox when it draws every
/// override the checkbox sets, else the SwiftUI facade (which writes no
/// state). Writes a +1 retained state through `outState` and returns a +1
/// retained view.
@_cdecl("apsk_make_appkit_checkbox")
public func apskMakeAppKitCheckbox(
    _ cLabel: UnsafePointer<CChar>?,
    _ isChecked: Int32,
    _ overridesPointer: UnsafeMutableRawPointer,
    _ actionToken: UInt64,
    _ outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> UnsafeMutableRawPointer {
    let label = cLabel.map { String(cString: $0) } ?? ""
    let checkboxOverrides = Unmanaged<CheckboxOverrides>.fromOpaque(overridesPointer).takeUnretainedValue()
    let overrides = ToggleOverrides(checkbox: checkboxOverrides)
    guard APSKAppKitToggleFactory.supports(overrides) else {
        let hosted = CheckboxFacade.makeCheckbox(label: label, isOn: isChecked != 0,
                                                 overrides: checkboxOverrides, actionToken: actionToken)
        return Unmanaged.passRetained(hosted).toOpaque()
    }
    let (view, state) = APSKAppKitToggleFactory.make(label: label, isOn: isChecked != 0,
                                                     overrides: overrides, actionToken: actionToken)
    outState?.pointee = Unmanaged.passRetained(state).toOpaque()
    return Unmanaged.passRetained(view).toOpaque()
}
#endif
