// MaterialSemantic — Phase 5 v2 cross-facade helper.
//
// Resolves the Crystal-side AppleSemantic key (lowercase snake_case from
// `UI::DesignTokens::AppleSemantic#to_key`) into:
//
//   * A SwiftUI Material value for the per-widget modifier dispatch
//     (`.background(Material)`, `.presentationBackground(Material)`,
//     `.toolbarBackground(Material, for:)`).
//   * A boolean predicate `shouldSkipModifier` indicating that the caller
//     should emit NO material modifier (the `SystemResolved` sentinel —
//     used for widgets whose chrome is system-drawn).
//
// The approximation table from the v2 architecture doc:
//
//   menu              → .ultraThinMaterial
//   popover           → .regularMaterial
//   sidebar           → .regularMaterial   (SwiftUI has no first-class
//                                            sidebar Material; .regular is
//                                            the closest analogue)
//   sheet             → .thickMaterial
//   header_view       → .bar
//   window_background → .regularMaterial
//   hud_window        → .bar               (HUD chrome ≈ chrome-tinted bar)
//   titlebar          → .bar
//   system_resolved   → SKIP (no modifier)
//
// Used by NavigationSplitViewFacade, SheetFacade, PopoverFacade,
// TabViewFacade and ToolbarFacade through the three functions at the end of
// this file. They apply before iOS 26 and macOS 26. From 26 on the system
// draws sidebars, sheets, popovers and bars in its own Liquid Glass, so they
// return the view unchanged and the key has no effect.
//
// Per the brief.yml A1 spike: SwiftUI Material on iOS 16.4+ / macOS 13.3+
// exposes all the cases used here.

import SwiftUI

@available(iOS 15.0, macOS 12.0, *)
public enum MaterialSemanticResolver {
    /// True when the given Crystal-side key means "let Apple defaults
    /// apply" (no material modifier should be emitted by the facade).
    public static func shouldSkipModifier(_ key: String?) -> Bool {
        guard let k = key?.lowercased() else { return true }
        return k == "system_resolved" || k == "systemresolved" || k.isEmpty
    }

    /// SwiftUI Material lookup. Returns nil for `system_resolved` /
    /// nil / unknown keys — callers should check `shouldSkipModifier`
    /// first when nil should mean "no modifier", or treat nil as
    /// "platform default" when calling the modifier is unconditional.
    @available(iOS 15.0, macOS 12.0, *)
    public static func material(for key: String?) -> Material? {
        guard let k = key?.lowercased() else { return nil }
        switch k {
        case "menu":
            return .ultraThinMaterial
        case "popover":
            return .regularMaterial
        case "sidebar":
            return .regularMaterial
        case "sheet":
            return .thickMaterial
        case "header_view", "headerview":
            return .bar
        case "window_background", "windowbackground":
            return .regularMaterial
        case "hud_window", "hudwindow":
            return .bar
        case "titlebar":
            return .bar
        case "system_resolved", "systemresolved":
            return nil
        default:
            return nil
        }
    }

    // A glass effect belongs to the view it is put on, and its default shape
    // is a capsule. On a whole pane, sheet or bar host it would lay an oval of
    // glass over the content, so these functions leave glass to the system.

    /// The background of a split view's sidebar pane.
    static func sidebarBackground(_ sidebar: AnyView, key: String) -> AnyView {
        if #available(iOS 26.0, macOS 26.0, *) { return sidebar }
        guard let material = Self.material(for: key) else { return sidebar }
        return AnyView(sidebar.background(material))
    }

    /// The background of a presented sheet or popover.
    static func presentationBackground(_ body: AnyView, key: String) -> AnyView {
        if #available(iOS 26.0, macOS 26.0, *) { return body }
        if #available(iOS 16.4, macOS 13.3, *), let material = Self.material(for: key) {
            return AnyView(body.presentationBackground(material))
        }
        return body
    }

    /// The background of a tab bar or toolbar: the material *key* names, or
    /// the standard bar.
    static func barBackground(_ content: AnyView, key: String?) -> AnyView {
        if #available(iOS 26.0, macOS 26.0, *) { return content }
        if #available(iOS 16.0, macOS 13.0, *) {
            return AnyView(content.toolbarBackground(material(for: key) ?? .bar, for: .automatic))
        }
        return content
    }
}
