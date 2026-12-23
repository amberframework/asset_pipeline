// ToggleOverrides — per-Toggle overrides above ViewOverrides.
//
// toggleStyle : "switch" | "button" | "checkbox" | "expressive" | "system"
//               ("system": AppKit's own NSSwitch on macOS; nil and
//               "switch" mount the drawn system-look switch) — maps to SwiftUI's
//               `.toggleStyle(.switch / .button / .checkbox)`. nil =
//               `.switch` (the system default on iOS; macOS picks
//               `.checkbox` automatically inside Forms).
// disabled    : NSNumber bool. nil = enabled.
// drawnAppearance : "pill" | "rocker" | "slide" | "lamp_pill" — a
//               `UI::ToggleAppearance` other than Native; macOS mounts the
//               machined switch (AppKitMachinedSwitch.swift). nil = native.
// drawnTrackColor / drawnKnobColor / drawnOnColor / drawnLampColor : the
//               machined switch's colors, resolved for the current
//               appearance by the renderer. nil = the switch's defaults.

import Foundation

@objc(APSKToggleOverrides)
public class ToggleOverrides: ViewOverrides {
    @objc public var toggleStyle: String? = nil
    @objc public var disabled: NSNumber? = nil
    @objc public var drawnAppearance: String? = nil
    @objc public var drawnTrackColor: APSKThemePlatformColor? = nil
    @objc public var drawnKnobColor: APSKThemePlatformColor? = nil
    @objc public var drawnOnColor: APSKThemePlatformColor? = nil
    @objc public var drawnLampColor: APSKThemePlatformColor? = nil

    @objc public override init() { super.init() }
}
