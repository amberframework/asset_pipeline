import SwiftUI
import QuartzCore

// A native TabView removes the previous tab before the new tab appears.
// Transition the hosting layer while it still holds the outgoing contents.
final class APSKTabSwap {
    weak var host: APSKPlatformView?

    func binding(_ storage: IntStorage, count: Int) -> Binding<Int> {
        Binding(get: { storage.value }, set: { index in
            guard count > 0, index != storage.value, (0..<count).contains(index) else { return }
            let transition = CATransition()
            transition.type = .fade
            transition.timingFunction = AssetPipelineMotion.easeStandard.timingFunction
            #if os(macOS)
            let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            self.host?.wantsLayer = true
            let layer = self.host?.layer
            #else
            let reduced = UIAccessibility.isReduceMotionEnabled
            let layer = self.host?.layer
            #endif
            transition.duration = reduced ? AssetPipelineMotion.durationReducedMotion : AssetPipelineMotion.durationFast
            layer?.add(transition, forKey: kCATransition)
            storage.binding.wrappedValue = index
        })
    }
}

struct APSKListSelection<Content: View>: View {
    @APSKViewState private var current: Int?
    @Namespace private var marker
    let content: (Binding<Int?>, Namespace.ID) -> Content
    var body: some View { content($current, marker) }
}

// A sidebar owns one marker across sections. Normal lists, including forms
// with embedded controls, must never pick up a row selection gesture.
struct APSKSidebarItem: ViewModifier {
    let index: Int
    let selection: Binding<Int?>
    let namespace: Namespace.ID?
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func choose(enabled: Bool) {
        if enabled && selection.wrappedValue != index { selection.wrappedValue = index }
    }

    func body(content: Content) -> some View {
        let selected = selection.wrappedValue == index
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background {
                if selected {
                    let marker = RoundedRectangle(cornerRadius: 6).fill(.tint.opacity(0.2))
                    if let namespace, !reduced {
                        marker.matchedGeometryEffect(id: "row", in: namespace)
                    } else {
                        marker.transition(.opacity)
                    }
                }
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
            .simultaneousGesture(TapGesture().onEnded {
                withAnimation(reduced ? APSKDefaultMotion.fade : APSKDefaultMotion.fast) {
                    choose(enabled: enabled)
                }
            })
    }
}
