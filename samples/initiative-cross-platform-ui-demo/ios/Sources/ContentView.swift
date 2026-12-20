import SwiftUI
import UIKit

struct ContentView: View {
    let slug: String

    var body: some View {
        let host = CascadeHost(slug: slug)
            .accessibilityIdentifier("cascade-root-host")
        if slug == "demo-dashboard" {
            // A tab view needs a finite height to lay out the selected tab.
            GeometryReader { viewport in
                host.frame(width: viewport.size.width, height: viewport.size.height)
            }
        } else {
            // Keep tall forms scrollable and top-aligned on smaller phones.
            ScrollView(.vertical, showsIndicators: false) {
                host.frame(maxWidth: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

/// Bridges a Crystal-produced UIView into the SwiftUI tree.
struct CascadeHost: UIViewRepresentable {
    let slug: String

    func makeUIView(context: Context) -> UIView {
        if let view = CascadeBridge.render(slug: slug) {
            return view
        }
        let fallback = UILabel()
        fallback.text = "render failed: \(slug)"
        fallback.accessibilityIdentifier = "cascade-root-fallback"
        return fallback
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
