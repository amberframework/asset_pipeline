// TabViewFacade — SwiftUI TabView bridge.
//
// One child per tab. The TabViewOverrides carries the parallel
// `tabLabels` + `tabIcons` arrays whose length matches the child count.
// Each tab is wrapped in a `.tabItem { Label(...) }`.
//
// `selectedTintColor` overrides the brand-cascade tint specifically for
// this TabView; SwiftUI applies it via `.tint()` scoped to the TabView.

import SwiftUI
import Foundation

@objc(APSKTabViewFacade)
public class TabViewFacade: NSObject {
    @objc public static func makeTabView(
        childViews: [APSKPlatformView],
        overrides: TabViewOverrides
    ) -> APSKPlatformView {
        let labels = overrides.tabLabels
        let icons = overrides.tabIcons
        let count = childViews.count
        let storage = IntStorage(initial: overrides.selectedIndex, token: 0)

        var content: AnyView = AnyView(
            TabView(selection: storage.binding) {
                ForEach(0..<count, id: \.self) { idx in
                    APSKHostedChild(view: childViews[idx])
                        .tabItem {
                            let label = idx < labels.count ? labels[idx] : ""
                            let icon = idx < icons.count ? icons[idx] : ""
                            if !icon.isEmpty && !label.isEmpty {
                                Label(label, systemImage: icon)
                            } else if !icon.isEmpty {
                                Image(systemName: icon)
                            } else {
                                Text(label)
                            }
                        }
                        .tag(idx)
                }
            }
        )

        if let tint = overrides.selectedTintColor {
            #if canImport(UIKit)
            content = AnyView(content.tint(Color(uiColor: tint)))
            #else
            content = AnyView(content.tint(Color(nsColor: tint)))
            #endif
        }

        content = barBackground(content, materialSemantic: overrides.materialSemantic)
        content = CommonModifiers.apply(content, overrides: overrides)
        return HostingHelpers.host(TabHost(storage: storage, content: content))
    }

    /// The tab bar's background on systems before iOS 26 and macOS 26: the
    /// material *materialSemantic* names, or the standard bar.
    ///
    /// From 26 on the system draws the bar in its own Liquid Glass, so this
    /// adds nothing, and `materialSemantic` has no effect there. A glass
    /// effect belongs to the view it is put on: on the TabView it would cover
    /// the content of every tab with a capsule of glass.
    static func barBackground(_ tabs: AnyView, materialSemantic: String?) -> AnyView {
        if #available(iOS 26.0, macOS 26.0, *) { return tabs }
        if #available(iOS 16.0, macOS 13.0, *) {
            let material = MaterialSemanticResolver.material(for: materialSemantic ?? "system_resolved") ?? .bar
            return AnyView(tabs.toolbarBackground(material, for: .automatic))
        }
        return tabs
    }
}

private struct TabHost<Content: View>: View {
    @ObservedObject var storage: IntStorage
    let content: Content
    var body: some View { content }
}
