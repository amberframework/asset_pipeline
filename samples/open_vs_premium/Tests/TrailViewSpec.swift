import AppKit
import SwiftUI

// Measure the rendered panels in one coordinate space, independent of the breakpoint.
private final class ReviewProbe: TrailPresentation {
    let edition = OpenTrail().edition
    var artworkFrame = CGRect.zero
    var toolsFrame = CGRect.zero

    func artwork(for pack: Pack) -> some View {
        OpenTrail().artwork(for: pack)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { self.artworkFrame = $0 }
    }

    func reviewTools(for pack: Pack) -> some View {
        Color.clear.frame(height: 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { self.toolsFrame = $0 }
    }
}

// Edit list has its own prominent style. Only Restart demo inherits this style.
private struct RestartProbe: PrimitiveButtonStyle {
    let register: (Configuration) -> Void
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onAppear {
            precondition(enabled, "Restart demo is disabled")
            register(configuration)
        }
    }
}

@main
@MainActor
private enum TrailViewSpec {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 699, height: 844),
                              styleMask: .borderless, backing: .buffered, defer: false)
        checkReview(in: window, width: 699, expected: .vertical)
        checkReview(in: window, width: 700, expected: .horizontal)
        checkReview(in: window, width: 701, expected: .horizontal)
    }

    private static func checkReview(in window: NSWindow, width: CGFloat, expected: Axis) {
        var pack = Pack()
        pack.set(.water, packed: true)
        precondition(pack.complete && !pack.reviewing)
        pack.review()
        let probe = ReviewProbe()
        var buttons: [PrimitiveButtonStyleConfiguration] = []
        let screen = TrailView(pack: Binding(get: { pack }, set: { pack = $0 }), presentation: probe)
            .buttonStyle(RestartProbe { buttons.append($0) })
        let view = NSHostingView(rootView: screen)
        window.setContentSize(NSSize(width: width, height: 844))
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
        precondition(!window.isVisible && view.bounds.width == width, "Wrong offscreen width")

        let art = probe.artworkFrame
        let tools = probe.toolsFrame
        precondition(!art.isEmpty && !tools.isEmpty, "Missing review geometry at \(width)")
        let stacked = art.maxY <= tools.minY && art.minX < tools.midX && tools.midX < art.maxX
        let beside = art.maxX <= tools.minX && art.minY < tools.midY && tools.midY < art.maxY
        precondition(expected == .vertical ? stacked : beside,
                     "Expected \(expected) at \(width), got artwork \(art) and tools \(tools)")
        print("PASS", width, expected, "artwork", art, "tools", tools)

        precondition(buttons.count == 1, "Expected exactly one Restart demo button")
        precondition(pack.complete && pack.progress == 1 && pack.reviewing)
        buttons[0].trigger()
        precondition(pack.packed == [.map, .jacket, .snack] && pack.progress == 0.75 && !pack.reviewing,
                     "Restart demo failed to restore the original checklist")
        print("PASS Restart demo restored map, jacket and snack at 75% and exited review")
    }
}
