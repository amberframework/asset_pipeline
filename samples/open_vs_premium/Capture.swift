#if os(macOS)
import AppKit
import SwiftUI

/// Exercise the shipped screen in an ordered-out window without screen recording.
@MainActor
enum Capture {
    private struct Screen: View {
        @ObservedObject var state: TripState

        var body: some View {
            TrailView(pack: $state.pack, presentation: OpenTrail())
        }
    }

    static func run(in folder: URL) throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let state = TripState()
        let freshTrip = TripState()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 816, height: 512),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let view = NSHostingView(rootView: Screen(state: state))
        window.contentView = view

        func snapshot(_ label: String, dark: Bool = false, narrow: Bool = false) throws {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.setContentSize(narrow ? NSSize(width: 390, height: 844) : NSSize(width: 816, height: 512))
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
            guard !window.isVisible, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { throw CocoaError(.fileWriteUnknown) }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: folder.appendingPathComponent(label + ".png"))
            print(label, bitmap.pixelsWide, bitmap.pixelsHigh, "visible:", window.isVisible)
        }

        try snapshot("narrow", narrow: true)
        try snapshot("checklist")
        let controls = switches(in: view)
        print("switch states", controls.map { $0.state.rawValue })
        fflush(stdout)
        guard controls.count == Pack.Item.allCases.count,
              let water = controls.first(where: { $0.state == .off }) else { throw CaptureError.switchUnavailable }
        water.performClick(nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
        guard state.pack.complete else { throw CaptureError.waterStillMissing }
        print("PASS native switch completed the pack")
        try snapshot("packed")
        state.pack.review()
        guard state.pack.reviewing, freshTrip.pack == Pack() else { throw CaptureError.reviewFailed }
        try snapshot("review")
        try snapshot("review-dark", dark: true)
        state.pack.edit()
        state.pack.set(.water, packed: false)
        guard state.pack == Pack() else { throw CaptureError.editFailed }
        try snapshot("edited")
    }

    private static func switches(in view: NSView) -> [NSSwitch] {
        if let control = view as? NSSwitch { return [control] }
        return view.subviews.flatMap { switches(in: $0) }
    }

    private enum CaptureError: Error {
        case switchUnavailable, waterStillMissing, reviewFailed, editFailed
    }
}
#endif
