// ButtonLook — which look a `UI::Button` gets from its style and its role,
// and whether its background takes an exact height.

import Foundation

/// The platforms whose buttons look different for the same style and role.
enum APSKButtonPlatform: CaseIterable {
    case iOS
    case macOS

    static var current: APSKButtonPlatform {
        #if os(macOS)
        return .macOS
        #else
        return .iOS
        #endif
    }

    /// `ButtonStyle::Default`, a bordered system button: SwiftUI's own choice
    /// on macOS. On iOS SwiftUI would choose plain text, so it is named.
    var defaultLook: APSKButtonLook {
        switch self {
        case .iOS: return .bordered
        case .macOS: return .automatic
        }
    }
}

/// The looks `ButtonFacade` draws.
enum APSKButtonLook: CaseIterable {
    /// No SwiftUI button style: the system picks one.
    case automatic
    case prominent
    case tinted
    case bordered
    case borderless

    /// The look for a style and a role as `ButtonOverrides` carries them.
    ///
    /// 1. A style the app chose wins over the role.
    /// 2. Without a style, `primary` is filled on iOS and `secondary` is
    ///    bordered.
    /// 3. Every other button has the platform's default look.
    static func resolve(style: String?, role: String?, platform: APSKButtonPlatform) -> APSKButtonLook {
        switch style {
        case "prominent": return .prominent
        case "tinted": return .tinted
        case "bordered": return .bordered
        case "borderless": return .borderless
        case nil: return lookWithoutStyle(role: role, platform: platform)
        default: return platform.defaultLook
        }
    }

    /// The height an iOS button is drawn at, background included: the one the
    /// app gave as both minimum and maximum. Any other pair gives nil, and the
    /// background keeps the size of its style. On macOS it is always nil,
    /// because AppKit's button backgrounds have fixed heights.
    static func exactHeight(minimum: NSNumber?, maximum: NSNumber?, platform: APSKButtonPlatform) -> CGFloat? {
        guard platform == .iOS, let minimum, let maximum, minimum.doubleValue == maximum.doubleValue else { return nil }
        return CGFloat(minimum.doubleValue)
    }

    private static func lookWithoutStyle(role: String?, platform: APSKButtonPlatform) -> APSKButtonLook {
        if role == "secondary" { return .bordered }
        if role == "primary" && platform == .iOS { return .prominent }
        return platform.defaultLook
    }
}
