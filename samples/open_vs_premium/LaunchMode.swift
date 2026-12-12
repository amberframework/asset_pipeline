import Foundation

enum LaunchMode: Equatable {
    case interactive
    case capture(URL)

    init(arguments: [String]) throws {
        guard arguments.dropFirst().first == "--capture" else {
            self = .interactive
            return
        }
        guard arguments.count == 3 else { throw CocoaError(.fileWriteInvalidFileName) }
        self = .capture(URL(fileURLWithPath: arguments[2]))
    }
}
