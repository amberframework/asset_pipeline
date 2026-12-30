import SwiftUI
import UIKit

@MainActor
enum PhoneLayout {
    static let screens = ["demo-sign-in", "demo-dashboard", "demo-detail", "demo-settings", "demo-tier-three"]

    // Portrait point sizes. Mount in the safe content area of each device.
    // The last row is the old compatibility viewport, a negative control.
    static let sizes = [(375, 667, 20, 0), (402, 874, 62, 34),
                        (440, 956, 62, 34), (320, 568, 20, 0)]

    static func run() async {
        guard ProcessInfo.processInfo.environment["CASCADE_LAYOUT"] == "1" else { return }
        try? await Task.sleep(for: .milliseconds(500))
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let parent = scene.keyWindow?.rootViewController else { return }
        let output = URL.documentsDirectory.appending(path: "layout.txt")
        var results = ""
        for (width, height, top, bottom) in sizes {
            for large in [false, true] {
                for slug in screens where width != 320 || slug == screens[0] {
                    let host = UIHostingController(rootView: ContentView(slug: slug)
                        .dynamicTypeSize(large ? .xxxLarge : .large))
                    parent.addChild(host)
                    host.safeAreaRegions = []
                    host.traitOverrides.preferredContentSizeCategory = large ? .extraExtraExtraLarge : .large
                    host.view.frame = CGRect(x: 0, y: top, width: width, height: height - top - bottom)
                    parent.view.addSubview(host.view)
                    host.didMove(toParent: parent)
                    host.view.layoutIfNeeded()
                    try? await Task.sleep(for: .milliseconds(350))
                    host.view.layoutIfNeeded()
                    var audit = NativeLayout(root: host.view)
                    let size = large ? "largest" : "default"
                    results += audit.report("\(width)x\(height) \(size) \(slug)")
                    try? results.write(to: output, atomically: true, encoding: .utf8)
                    host.willMove(toParent: nil)
                    host.view.removeFromSuperview()
                    host.removeFromParent()
                }
            }
        }
        try? (results + "DONE\n").write(to: output, atomically: true, encoding: .utf8)
    }
}
