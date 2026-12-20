import UIKit
import Combine

// Real hosted button, the same reveal entry point used by a mounted screen,
// and display callbacks in the simulator. No animation is mocked or slowed.
@main
@MainActor
final class PhoneTiming: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var ticks = [CFTimeInterval]()
    private var phases = [(APSKActionPhaseKind, CFTimeInterval)]()
    private var changes: AnyCancellable?

    @objc private func frame(_ link: CADisplayLink) {
        ticks.append(link.timestamp)
    }

    func application(_ app: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let host = UIViewController()
        let screen = UIWindow(frame: UIScreen.main.bounds)
        screen.rootViewController = host
        window = screen
        screen.makeKeyAndVisible()
        var rawState: UnsafeMutableRawPointer?
        let button = ButtonFacade.makeReactiveButton(label: "Book", overrides: ButtonOverrides(),
                                                     actionToken: 0, outState: &rawState)
        guard let rawState else { return false }
        let state = Unmanaged<APSKButtonState>.fromOpaque(rawState).takeRetainedValue()
        state.actionPhase.runsActions = true
        button.translatesAutoresizingMaskIntoConstraints = true
        button.frame = CGRect(x: 60, y: 180, width: 240, height: 72)
        host.view.addSubview(button)
        Task {
            try await Task.sleep(for: .seconds(2))
            await sample(button, phase: state.actionPhase)
        }
        return true
    }

    private func sample(_ button: UIView, phase: APSKActionPhaseState) async {
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        changes = phase.$phase.sink { [weak self] in self?.phases.append(($0, CACurrentMediaTime())) }
        let pointer = Unmanaged.passUnretained(button).toOpaque()
        let start = CACurrentMediaTime()
        revealContent(pointer, 0)
        let accepted = phase.begin()
        CATransaction.flush()
        try? await Task.sleep(for: .milliseconds(50))
        let elapsed = CACurrentMediaTime() - start
        let midway = button.layer.presentation()?.opacity ?? -1
        let pending = phase.phase == .pending && !phase.begin()
        let left = AssetPipelineMotion.durationFast - (CACurrentMediaTime() - start)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        let end = button.layer.presentation()?.opacity ?? -1
        let busy = phase.phase == .busy && !phase.begin()
        phase.finish(.success, message: nil)
        let held = phase.phase == .busy
        try? await Task.sleep(for: .seconds(AssetPipelineMotion.holdBusyMin + AssetPipelineMotion.holdSuccess + 0.1))
        let returned = phase.phase == .idle && phase.begin()
        phase.finish(.failure, message: "Try again")
        let states = phases.map { $0.0 }
        let expected: [APSKActionPhaseKind] = [.idle, .pending, .busy, .success, .idle, .pending, .error]
        let valid = states == expected &&
            phases[3].1 - phases[2].1 >= AssetPipelineMotion.holdBusyMin - 0.001 &&
            phases[4].1 - phases[3].1 >= AssetPipelineMotion.holdSuccess - 0.001
        let intervals = zip(ticks, ticks.dropFirst()).map { $1 - $0 }
        let worst = intervals.max() ?? 1
        let hz = Double(intervals.count) / max(0.001, intervals.reduce(0, +))
        let passed = accepted && pending && busy && held && returned && valid &&
            elapsed < AssetPipelineMotion.delayBusy && midway > 0 && midway < 1 && end > 0.99 &&
            worst <= 1.0 / 60 + 0.0001
        let misses = zip(ticks, intervals).filter { $1 > 1.0 / 60 + 0.0001 }.map {
            "at \($0.0 - start)s for \($0.1)s"
        }
        let log = """
        Button reveal at \(elapsed) seconds = \(midway), at fast deadline = \(end)
        Action changes \(phases.map { "\($0.0) \($0.1 - start)" })
        Display callbacks \(intervals.count), average Hz \(hz), worst interval \(worst)
        Late frames \(misses)
        \(passed ? "PASS" : "FAIL")
        """
        let file = URL.documentsDirectory.appending(path: "timing.txt")
        try? log.write(to: file, atomically: true, encoding: .utf8)
    }
}
