import AppKit
import SwiftUI

// Keep the actual button and prominent styling. Record its SwiftUI action and
// enabled state on appearance and on each change to the disabled modifier.
private struct PrimaryProbe: ViewModifier {
    let style: RecordingStyle

    func body(content: Content) -> some View {
        content.buttonStyle(style)
    }
}

private struct RecordingStyle: PrimitiveButtonStyle {
    let title: String
    let trip: TestTrip
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .modifier(TrailPrimaryStyle())
            .onChange(of: enabled, initial: true) {
                trip.buttons.append((title, enabled, configuration))
            }
    }
}

@Observable
private final class TestTrip: TrailPresentation {
    var pack = Pack()
    @ObservationIgnored var buttons: [(String, Bool, PrimitiveButtonStyleConfiguration)] = []
    let edition = OpenTrail().edition

    func artwork(for pack: Pack) -> some View { OpenTrail().artwork(for: pack) }
    func reviewTools(for pack: Pack) -> some View { EmptyView() }
    func primaryStyle(for title: String) -> PrimaryProbe {
        PrimaryProbe(style: RecordingStyle(title: title, trip: self))
    }
}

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
        checkPrimaryButtons(in: window)
    }

    private static func checkPrimaryButtons(in window: NSWindow) {
        @Bindable var trip = TestTrip()
        let view = NSHostingView(rootView: TrailView(pack: $trip.pack, presentation: trip))
        window.contentView = view

        // Consume each registration once. A missing control or a stale enabled
        // state must fail even when the previous screen had the same button.
        func button(_ title: String, enabled: Bool) -> PrimitiveButtonStyleConfiguration {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
            precondition(!window.isVisible)
            precondition(trip.buttons.count == 1,
                         "Expected exactly one \(title) button update at \(trip.pack.packed.count) items")
            let (label, available, action) = trip.buttons.removeFirst()
            precondition(label == title && available == enabled,
                         "Expected \(title) enabled=\(enabled) at \(trip.pack.packed.count) items, got \(label) enabled=\(available)")
            return action
        }

        precondition(trip.pack == Pack())
        _ = button("Review trip", enabled: false)
        trip.pack.set(.water, packed: true)
        precondition(trip.pack.complete && !trip.pack.reviewing)
        button("Review trip", enabled: true).trigger()
        precondition(trip.pack.complete && trip.pack.reviewing, "Review trip failed to open review")
        button("Edit list", enabled: true).trigger()
        precondition(trip.pack.complete && !trip.pack.reviewing, "Edit list failed to restore the full checklist")
        _ = button("Review trip", enabled: true)
        trip.pack.set(.water, packed: false)
        _ = button("Review trip", enabled: false)
        precondition(trip.pack == Pack(), "Expected the original three items after editing")
        print("PASS Review trip disabled at three, enabled at four, opened review, Edit list kept four, disabled at three")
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
