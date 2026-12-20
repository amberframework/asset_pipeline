// LabelFacade — SwiftUI Text(_:) bridge.
//
// Default (empty LabelOverrides): system body font, `.primary` foreground
// (Apple-tracking light/dark), `.leading` alignment, unlimited line wrap.
// Overrides surface only via the ViewOverrides cascade or the
// LabelOverrides knobs (semantic role, alignment, line cap).
//
// Phase 3 Remediation 4: the facade now holds an `APSKLabelState`
// `@ObservedObject` so Crystal-side `text=` mutations propagate to the
// rendered SwiftUI body. The caller (Crystal renderer) writes the state
// pointer back through the `outState` UnsafeMutablePointer so it can later
// dispatch `apsk_label_set_text` to mutate `state.text`.

import SwiftUI
import Foundation

@objc(APSKLabelFacade)
public class LabelFacade: NSObject {
    /// Static-construction entry point retained for back-compat. Renderers
    /// that don't yet need a reactive label path keep calling this and
    /// receive a non-observable label exactly as before Remediation 4.
    @objc public static func makeLabel(
        text: String,
        overrides: LabelOverrides
    ) -> APSKPlatformView {
        return makeReactiveLabel(
            text: text, overrides: overrides, outState: nil
        )
    }

    /// Reactive-construction entry. When `outState` is non-nil the facade
    /// allocates an `APSKLabelState`, retains it with `passRetained`, writes
    /// the opaque pointer through `outState`, and binds the SwiftUI body to
    /// observe `state.text`.
    ///
    /// `outState` is nullable so the legacy non-reactive path can route
    /// through the same implementation without forcing every call-site to
    /// allocate an out-parameter slot.
    @objc public static func makeReactiveLabel(
        text: String,
        overrides: LabelOverrides,
        outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    ) -> APSKPlatformView {
        let state = APSKLabelState(text: text)

        // Hand the +1 retain to Crystal. The state object stays alive
        // until `apsk_state_release` drops the retain (driven by
        // NativeHandle#release! on the Crystal side).
        if let outState = outState {
            outState.pointee = Unmanaged.passRetained(state).toOpaque()
        }

        let body = APSKLabelHost(state: state, overrides: overrides)
        return HostingHelpers.host(body)
    }
}

// Hosted SwiftUI view that observes the label state and rebuilds its
// modifier chain on every published change. The modifier chain is the
// same one the previous static facade applied, lifted into a `var body`
// so SwiftUI can re-evaluate it.
struct APSKLabelHost: View {
    @ObservedObject var state: APSKLabelState
    let overrides: LabelOverrides
    private let theme = NativeTheme.current

    var body: some View {
        var content: AnyView = AnyView(Self.text(state.text, overrides: overrides))

        // Font size + weight. Apply `.font(.system(size:weight:))` when
        // a Crystal-side `UI::Font.size` / `UI::Font.weight` override
        // surfaces. Without this the Crystal `Font` value was silently
        // dropped on the floor and every Label rendered at SwiftUI's
        // body default (~17pt regular), which is why the Phase 6
        // sign-in "Cascade" wordmark looked identical in weight and
        // size to the subtitle below it. The weight rawValue mapping
        // mirrors ButtonOverrides' convention.
        if let theme {
            let weight = Font.Weight(rawValue: overrides.fontWeight?.intValue ?? 0) ?? .regular
            let size = overrides.fontSize.map { CGFloat($0.doubleValue) }
            content = AnyView(content.font(theme.font(display: (overrides.displayFont?.boolValue ?? false), size: size).weight(weight)))
        } else if let sz = overrides.fontSize, sz.doubleValue > 0 {
            let weight: Font.Weight
            if let w = overrides.fontWeight {
                weight = Font.Weight(rawValue: w.intValue) ?? .regular
            } else {
                weight = .regular
            }
            content = AnyView(content.font(.system(size: CGFloat(sz.doubleValue), weight: weight)))
        } else if let w = overrides.fontWeight {
            // No explicit size but explicit weight — keep the body
            // font and just override the weight via `.fontWeight()`.
            let weight = Font.Weight(rawValue: w.intValue) ?? .regular
            content = AnyView(content.fontWeight(weight))
        }

        switch overrides.labelRole {
        case "primary":
            content = AnyView(content.foregroundStyle(.primary))
        case "secondary":
            content = AnyView(content.foregroundStyle(.secondary))
        case "tertiary":
            content = AnyView(content.foregroundStyle(.tertiary))
        case "quaternary":
            content = AnyView(content.foregroundStyle(.quaternary))
        default:
            break
        }

        if let theme, overrides.foregroundColor == nil {
            content = AnyView(content.foregroundStyle(APSKThemeMountColors.swiftColor(theme.text(overrides.labelRole))))
        }
        switch overrides.textAlignment {
        case "leading":  content = AnyView(content.multilineTextAlignment(.leading))
        case "center":   content = AnyView(content.multilineTextAlignment(.center))
        case "trailing": content = AnyView(content.multilineTextAlignment(.trailing))
        default: break
        }

        if let n = overrides.numberOfLines, n.intValue > 0 {
            content = AnyView(content.lineLimit(n.intValue))
        }

        // Phase 6.11 — strikethrough modifier. Applied last among the
        // text-shaping modifiers so it observes the resolved font + color.
        if let st = overrides.strikethrough, st.boolValue {
            content = AnyView(content.strikethrough(true))
        }

        if let lineHeight = overrides.lineHeight {
            content = AnyView(content.lineSpacing(Self.lineSpacing(for: CGFloat(lineHeight.doubleValue), overrides: overrides)))
        }

        if Self.hasTrailingLink(overrides) {
            // A link run takes the tint, not its foreground attribute; the
            // link keeps the label's own ink unless it names a color.
            content = AnyView(content.tint(overrides.trailingLinkColor == nil ? theme?.color(\.link) ?? Self.linkColor(overrides) : Self.linkColor(overrides)))
            let token = overrides.trailingLinkActionToken
            content = AnyView(content.environment(\.openURL, OpenURLAction { url in
                switch Self.linkClick(url: url, token: token) {
                case .callsBack:
                    CallbackBridge.fire(token: token, value: 0)
                    return .handled
                case .ignored:
                    return .discarded
                case .opensURL:
                    return .systemAction
                }
            }))
        }

        content = CommonModifiers.apply(content, overrides: overrides)
        return content
    }

    /// The URL of a link that calls back rather than opening anything.
    static let callbackLinkURL = URL(string: "apsk-trailing-link:tap")!

    /// Whether the label draws a trailing link: link text that is not empty.
    static func hasTrailingLink(_ overrides: LabelOverrides) -> Bool {
        guard let linkText = overrides.trailingLinkText else { return false }
        return !linkText.isEmpty
    }

    /// The link's destination: its URL when it parses with a scheme
    /// (`https:`, `mailto:`), else the callback URL (a click then calls
    /// back, or does nothing with no callback). A string with no scheme,
    /// which `URL(string:)` would take as a relative URL, has none.
    static func linkURL(_ overrides: LabelOverrides) -> URL {
        guard let string = overrides.trailingLinkUrl, !string.isEmpty,
              let url = URL(string: string), let scheme = url.scheme, !scheme.isEmpty
        else { return callbackLinkURL }
        return url
    }

    enum LinkClick: Equatable { case callsBack, opensURL, ignored }

    /// What a click on the link does: a registered callback wins; else the
    /// system opens a real URL; the callback URL with no callback does
    /// nothing, so the private scheme never reaches the system.
    static func linkClick(url: URL, token: UInt64) -> LinkClick {
        if token != 0 { return .callsBack }
        return url == callbackLinkURL ? .ignored : .opensURL
    }

    /// The label's text, with its tracking and, after it, the trailing link
    /// as one underlined link run, so the link wraps with the paragraph and
    /// VoiceOver reads it as a link inside it.
    static func text(_ string: String, overrides: LabelOverrides) -> Text {
        var text = Text(string)
        if hasTrailingLink(overrides), let linkText = overrides.trailingLinkText {
            var link = AttributedString(linkText)
            link.link = linkURL(overrides)
            link.underlineStyle = .single
            text = string.isEmpty ? Text(link) : text + Text(" ") + Text(link)
        }
        if let tracking = overrides.tracking, tracking.doubleValue != 0 {
            text = text.tracking(CGFloat(tracking.doubleValue))
        }
        return text
    }

    /// The trailing link's ink: its own color, else the label's.
    static func linkColor(_ overrides: LabelOverrides) -> Color {
        if let color = overrides.trailingLinkColor ?? overrides.foregroundColor {
            #if os(macOS)
            return Color(nsColor: color)
            #else
            return Color(uiColor: color)
            #endif
        }
        switch overrides.labelRole {
        case "secondary": return .secondary
        case "tertiary": return Color.primary.opacity(0.5)
        case "quaternary": return Color.primary.opacity(0.25)
        default: return .primary
        }
    }

    /// The line spacing that brings the label font's natural line height up
    /// to *lineHeight*; none at or below it.
    static func lineSpacing(for lineHeight: CGFloat, overrides: LabelOverrides) -> CGFloat {
        #if os(macOS)
        let size = overrides.fontSize.map { CGFloat($0.doubleValue) } ?? NSFont.systemFontSize
        let font = NSFont.systemFont(ofSize: size)
        let natural = font.ascender - font.descender + font.leading
        #else
        let size = overrides.fontSize.map { CGFloat($0.doubleValue) } ?? UIFont.labelFontSize
        let natural = UIFont.systemFont(ofSize: size).lineHeight
        #endif
        return max(0, lineHeight - natural)
    }
}

// Local `Font.Weight` rawValue init. Matches the convention used by
// ButtonFacade.swift so Crystal's `populate_label` and `populate_button`
// can emit the same integer rawValues for the same Crystal weight
// Symbols.
private extension Font.Weight {
    init?(rawValue: Int) {
        switch rawValue {
        case -3: self = .ultraLight
        case -2: self = .thin
        case -1: self = .light
        case 0: self = .regular
        case 1: self = .medium
        case 2: self = .semibold
        case 3: self = .bold
        case 4: self = .heavy
        case 5: self = .black
        default: return nil
        }
    }
}
