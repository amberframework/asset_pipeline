import Foundation

// The existing regression scenes, until the Workshop boards are available.
// Both processes use the same epoch, so render time cannot accumulate drift.
struct Story {
    struct Beat: Hashable {
        let slug: String
        let caption: String
        let dark: Bool
        init(_ slug: String, _ caption: String, dark: Bool = false) {
            self.slug = "demo-" + slug
            self.caption = caption
            self.dark = dark
        }
    }

    static let beats = [
        Beat("sign-in", "Sign in"),
        Beat("dashboard", "Open the dashboard"),
        Beat("detail", "View details"),
        Beat("detail", "Switch to dark mode", dark: true),
        Beat("settings", "Check settings", dark: true),
        Beat("tier-three", "Explore platform controls", dark: true)
    ]
    static let seconds = 5.0
    static let duration = Double(beats.count) * seconds

    static func beat(at elapsed: TimeInterval) -> Beat? {
        guard elapsed >= 0, elapsed < duration else { return nil }
        return beats[Int(elapsed / seconds)]
    }
}
