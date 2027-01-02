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

    /// Runs *work* on the main thread and ends the test process with *message*
    /// when it takes longer than *seconds*. A layout without end never comes
    /// back to the test, so only another thread can stop it; XCTest then
    /// reports the test as crashed and goes on with the next one.
    func within(seconds: TimeInterval, _ message: String, _ work: () -> Void) {
        let finished = DispatchSemaphore(value: 0)
        let watcher = Thread {
            if finished.wait(timeout: .now() + seconds) == .timedOut {
                fatalError("Not finished after \(seconds) s: \(message)")
            }
        }
        watcher.start()
        work()
        finished.signal()
    }

    /// Lays the window out until its hosted views have their sizes.
    func settle() {
        for _ in 0..<4 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }
}
