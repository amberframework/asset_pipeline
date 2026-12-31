import UIKit
import XCTest

/// A test that lays its views out in a window of the app's own scene.
class CascadeWindowTestCase: XCTestCase {
    private(set) var window: UIWindow!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
    }

    override func tearDownWithError() throws {
        window?.isHidden = true
        window = nil
        try super.tearDownWithError()
    }

    func show(_ view: UIView, width: CGFloat? = nil) {
        let root = window.rootViewController!.view!
        root.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 40).isActive = true
        view.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24).isActive = true
        if let width { view.widthAnchor.constraint(equalToConstant: width).isActive = true }
        settle()
    }

    /// Lays the window out until its hosted views have their sizes.
    func settle() {
        for _ in 0..<4 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }
}
