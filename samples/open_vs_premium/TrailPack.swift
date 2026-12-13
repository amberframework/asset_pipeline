import SwiftUI

@main
@MainActor
enum Launcher {
    static func main() throws {
        #if os(macOS)
        if case let .capture(folder) = try LaunchMode(arguments: CommandLine.arguments) {
            try Capture.run(in: folder)
            return
        }
        #endif
        TrailPack.main()
    }
}

struct TrailPack: App {
    var body: some Scene {
        WindowGroup("Trail Pack") {
            TripWindow()
                #if os(macOS)
                .frame(minWidth: 360, idealWidth: 816, minHeight: 420, idealHeight: 512)
                #endif
        }
    }
}

final class TripState: ObservableObject {
    @Published var pack = Pack()
}

private struct TripWindow: View {
    @StateObject private var state = TripState()

    var body: some View {
        TrailView(pack: $state.pack, presentation: OpenTrail())
    }
}
