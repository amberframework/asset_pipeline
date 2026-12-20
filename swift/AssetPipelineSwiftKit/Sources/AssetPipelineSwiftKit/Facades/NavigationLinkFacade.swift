// NavigationLinkFacade — SwiftUI NavigationLink bridge.
//
// Crystal passes TWO children: index 0 is the destination view, index 1
// is the optional label child (when nil, the facade renders the label
// as a Text from the positional `label` arg).
//
// Default behavior (no overrides):
//   - Push transition (when embedded inside a NavigationStack)
//   - Label = positional `label` String, optionally with a leading
//     SF Symbol when `icon` override is set.
//   - SwiftUI default disclosure chevron in List contexts.

import SwiftUI
import Foundation

@objc(APSKNavigationLinkFacade)
public class NavigationLinkFacade: NSObject {
    @objc public static func makeNavigationLink(
        label: String,
        childViews: [APSKPlatformView],
        overrides: NavigationLinkOverrides
    ) -> APSKPlatformView {
        // childViews[0] = destination
        let destination: AnyView
        if let dest = childViews.first {
            destination = AnyView(APSKHostedChild(view: dest))
        } else {
            // Fallback destination — empty view (NavigationLink still
            // valid but tap is a no-op visually).
            destination = AnyView(EmptyView())
        }

        let source = childViews.indices.contains(1) ? childViews[1] : nil
        var content = AnyView(NavigationSource(source: source, destination: destination,
                                               title: label, symbol: overrides.icon))

        content = CommonModifiers.apply(content, overrides: overrides)
        return HostingHelpers.host(content)
    }
}

private struct NavigationSource: View {
    let source: APSKPlatformView?
    let destination: AnyView
    let title: String
    let symbol: String?
    @Namespace private var transition
    @Environment(\.accessibilityReduceMotion) private var reduced

    @ViewBuilder private var label: some View {
        if let source {
            APSKHostedChild(view: source)
        } else if let symbol {
            Label(title, systemImage: symbol)
        } else {
            Text(title)
        }
    }

    var body: some View {
        #if os(iOS)
        if #available(iOS 18.0, *), source != nil, !reduced {
            NavigationLink {
                destination.navigationTransition(.zoom(sourceID: "card", in: transition))
            } label: {
                label.matchedTransitionSource(id: "card", in: transition)
            }
        } else {
            NavigationLink { destination } label: { label }
        }
        #else
        NavigationLink { destination.modifier(APSKEntrance(slide: true)) } label: { label }
        #endif
    }
}
