import UIKit

/// Tells the capture script (scripts/ci_ui_audit.sh) that a screen is drawn.
///
/// `-DrawnSignal <name>` makes the app write the screen's slug to
/// `tmp/<name>` in its data container once the screen has had a size in the
/// active window for three display frames in a row. Without the argument
/// nothing runs.
final class DrawnSignal: NSObject {
    private static let framesNeeded = 3

    private weak var screen: UIView?
    private let slug: String
    private let file: URL
    private var frames = 0

    static func start(for screen: UIView, slug: String) {
        guard let name = UserDefaults.standard.string(forKey: "DrawnSignal"), !name.isEmpty else { return }
        let signal = DrawnSignal(screen: screen, slug: slug, name: name)
        // The display link keeps the signal alive until it is invalidated.
        CADisplayLink(target: signal, selector: #selector(frame)).add(to: .main, forMode: .common)
    }

    private init(screen: UIView, slug: String, name: String) {
        self.screen = screen
        self.slug = slug
        file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard let screen else { return link.invalidate() }
        let drawn = screen.window != nil && !screen.bounds.isEmpty
            && UIApplication.shared.applicationState == .active
        frames = drawn ? frames + 1 : 0
        guard frames == Self.framesNeeded else { return }
        link.invalidate()
        try? slug.write(to: file, atomically: true, encoding: .utf8)
    }
}
