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
        let swap = APSKTabSwap()
        let count = childViews.count
        let storage = IntStorage(initial: overrides.selectedIndex, token: 0)

        if let theme = NativeTheme.current, !childViews.isEmpty {
            let tabs = NativeTabs(theme: theme, storage: storage, views: childViews,
                                  labels: labels, icons: icons, tint: overrides.selectedTintColor)
            return HostingHelpers.host(CommonModifiers.apply(AnyView(tabs), overrides: overrides))
        }
        var content: AnyView = AnyView(
            TabView(selection: swap.binding(storage, count: count)) {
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

        // Phase 5 v2 — always apply `.toolbarBackground(.bar, for: .automatic)`
        // for the tab-bar chrome per brief.yml I-1: "SystemResolved does NOT
        // suppress TabView/Toolbar `.toolbarBackground(.bar, for: .automatic)`
        // — that's the canonical SwiftUI bar chrome, separate from the
        // setMaterial: surface." Per architecture doc lines 88-89, .tabBar
        // placement is iOS-only; .automatic is cross-platform-safe.
        //
        // When the caller overrides materialSemantic to a non-system role,
        // the resolved Material replaces .bar. Otherwise .bar is the default.
        //
        // Phase 5 v2 Rem1 — iOS 26+ / macOS 26+ Liquid Glass path: per
        // architecture doc lines 117 + 119-120, the 26+ SDKs swap the pre-26
        // per-widget modifier for `.glassEffect()`. `.glassEffect()` is
        // advisory only on this path — the system resolves material strength
        // regardless of the AppleSemantic + intensity inputs. This mirrors
        // the GlassBackgroundFacade.swift:64-70 reference pattern.
        if #available(iOS 26.0, macOS 26.0, *) {
            content = AnyView(content.glassEffect())
        } else if #available(iOS 16.0, macOS 13.0, *) {
            let materialKey: String = overrides.materialSemantic ?? "system_resolved"
            let mat: Material = MaterialSemanticResolver.material(for: materialKey) ?? .bar
            content = AnyView(content.toolbarBackground(mat, for: .automatic))
        }

        content = CommonModifiers.apply(content, overrides: overrides)
        let host = HostingHelpers.host(TabHost(storage: storage, content: content))
        swap.host = host
        return host
    }
}

private struct TabHost<Content: View>: View {
    @ObservedObject var storage: IntStorage
    let content: Content
    var body: some View { content }
}

private struct NativeTabs: View {
    let theme: NativeTheme
    @ObservedObject var storage: IntStorage
    let views: [APSKPlatformView]
    let labels, icons: [String]
    let tint: APSKThemePlatformColor?

    var body: some View {
        let index = views.indices.contains(storage.value) ? storage.value : 0
        VStack(spacing: 0) {
            #if os(macOS)
            bar(index)
            #endif
            APSKHostedChild(view: views[index]).id(index)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            #if os(iOS)
            bar(index)
            #endif
        }
    }

    private func bar(_ index: Int) -> some View {
        HStack(spacing: theme.gap) {
            ForEach(views.indices, id: \.self) { i in
                Button {
                    storage.binding.wrappedValue = i
                } label: {
                    VStack(spacing: theme.gap) {
                        if icons.indices.contains(i), !icons[i].isEmpty { Image(systemName: icons[i]) }
                        if labels.indices.contains(i) { Text(labels[i]).multilineTextAlignment(.center) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, theme.gap)
                    .foregroundStyle(i == index ? (tint.map(APSKThemeMountColors.swiftColor) ?? theme.accent()) : theme.color(\.secondary))
                    .background(i == index ? theme.color(\.field) : .clear,
                                in: RoundedRectangle(cornerRadius: theme.fieldRadius))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(i == index ? .isSelected : [])
            }
        }
        .padding(theme.gap).background(theme.color(\.panel))
    }
}
