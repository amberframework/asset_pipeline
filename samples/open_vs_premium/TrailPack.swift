import SwiftUI

@main
@MainActor
enum Launcher {
    static func main() throws {
        #if os(macOS)
        if CommandLine.arguments.dropFirst().first == "--capture" {
            guard CommandLine.arguments.count == 3 else { throw CocoaError(.fileWriteInvalidFileName) }
            try Capture.run(in: URL(fileURLWithPath: CommandLine.arguments[2]))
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
