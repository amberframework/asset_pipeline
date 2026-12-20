import AppKit
import SwiftUI

@main
@MainActor
struct Selection {
    static func main() {
        _ = NSApplication.shared
        let view = NSView()
        view.wantsLayer = true
        let tabs = APSKTabSwap()
        tabs.host = view
        let storage = IntStorage(initial: 0, token: 0)
        let binding = tabs.binding(storage, count: 3)
        for invalid in [-1, 0, 3] {
            binding.wrappedValue = invalid
            precondition(storage.value == 0 && view.layer?.animation(forKey: kCATransition) == nil)
        }
        for index in [2, 0] {
            binding.wrappedValue = index
            guard storage.value == index,
                  let animation = view.layer?.animation(forKey: kCATransition) as? CATransition,
                  animation.type == .fade, animation.duration == 0.15 else { print("Missing tab fade", view.layer?.animationKeys() ?? []); exit(1) }
        }
        var current: Int?
        let row = Binding<Int?>(get: { current }, set: { current = $0 })
        let sidebar = APSKSidebarItem(index: 2, selection: row, namespace: nil)
        sidebar.choose(enabled: false)
        precondition(current == nil)
        sidebar.choose(enabled: true)
        precondition(current == 2)
        APSKSidebarItem(index: 0, selection: row, namespace: nil).choose(enabled: true)
        precondition(current == 0)
        print("Tab bounds, cross-fades in both directions and disabled, first and returning sidebar taps passed")
    }
}
