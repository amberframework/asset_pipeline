import SwiftUI

struct RecordingView: View {
    @State private var beat = Story.beats[0]

    @State private var finished = false

    var body: some View {
        VStack(spacing: 0) {
            ContentView(slug: beat.slug).id(beat)
            Text(finished ? "" : beat.caption).font(.caption.weight(.semibold)).padding(10)
                .frame(maxWidth: .infinity).background(.bar)
        }
        .preferredColorScheme(beat.dark ? .dark : .light)
        .task {
            let directory = URL.documentsDirectory
            let trigger = directory.appending(path: "start")
            try? "ready".write(to: directory.appending(path: "ready"), atomically: true, encoding: .utf8)
            for _ in 0..<1200 {
                if let text = try? String(contentsOf: trigger, encoding: .utf8),
                   let epoch = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    await play(from: epoch)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    @MainActor private func play(from start: Double) async {
        var log = ""
        var previous: Story.Beat?
        while !Task.isCancelled {
            let elapsed = Date().timeIntervalSince1970 - start
            if elapsed >= Story.duration { break }
            if let next = Story.beat(at: elapsed), next != previous {
                previous = next
                beat = next
                for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                    scene.keyWindow?.overrideUserInterfaceStyle = next.dark ? .dark : .light
                }
                log += "\(elapsed) \(next.slug) \(next.dark)\n"
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
        // simctl emits a sample only when content changes. End the caption
        // at the out point so the last still scene retains its full duration.
        finished = true
        try? log.write(to: URL.documentsDirectory.appending(path: "beats.txt"), atomically: true, encoding: .utf8)
    }
}
