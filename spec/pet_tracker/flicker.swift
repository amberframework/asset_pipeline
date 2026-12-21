import UIKit

// Drives the real host through each route change and samples every display
// frame and every commit. Around the end of a transition only the destination root may be the
// topmost visible page at the center of the route outlet.
@MainActor final class FlickerSpec: NSObject {
    typealias S = ComponentStyle
    let host: Host
    let folder: URL
    var report = ""
    var frames = ""
    var passed = true
    private var link: CADisplayLink?
    private var steps = [(String, () -> Void, Double)]()
    private var stepName = ""
    private var stepStart: Double = 0
    private var span: Double = 0
    private var departed: ObjectIdentifier?
    private var destination: ObjectIdentifier?
    private var departedSeenAfterEnd = 0
    private var samplesAfterEnd = 0
    private var sampling = false
    private var commits: CFRunLoopObserver?

    init(_ host: Host) {
        self.host = host
        folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("flicker")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        super.init()
    }

    private var outlet: UIView? { host.chrome?.findComponent("route") }

    private func label(_ view: UIView?) -> String {
        guard let view else { return "none" }
        let id = ObjectIdentifier(view)
        if id == departed { return "departed" }
        if id == destination { return "destination" }
        return "other"
    }

    // The page the display shows at the outlet's center: the last subview
    // whose presentation layer is visible there.
    private func topmost() -> UIView? {
        guard let outlet else { return nil }
        let center = CGPoint(x: outlet.bounds.midX, y: outlet.bounds.midY)
        for view in outlet.subviews.reversed() where !view.isHidden {
            let layer = view.layer.presentation() ?? view.layer
            if layer.opacity < 0.5 { continue }
            if layer.frame.contains(center) { return view }
        }
        return nil
    }

    @objc private func tick(_ sender: CADisplayLink) {
        sample("frame", sender.targetTimestamp - stepStart)
    }

    // The display link runs before the frame's commit. A finished animation
    // can be removed in that same commit, so also sample the committed tree.
    private func observeCommits() {
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sample("commit", CACurrentMediaTime() - self.stepStart)
            }
        }
        if let observer { CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes) }
        commits = observer
    }

    private func sample(_ kind: String, _ time: Double) {
        guard sampling else { return }
        destination = host.content.map { ObjectIdentifier($0) }
        let top = topmost()
        var departedState = "-"
        if let outlet, let old = outlet.subviews.first(where: { ObjectIdentifier($0) == departed }) {
            let layer = old.layer.presentation() ?? old.layer
            departedState = String(
                format: "hidden=%d tx=%.1f ty=%.1f animations=%d", old.isHidden ? 1 : 0,
                layer.transform.m41, layer.transform.m42, old.layer.animationKeys()?.count ?? 0)
        }
        frames += String(format: "%@,%@,%.4f,%@,%@\n", stepName, kind, time, label(top), departedState)
        // The transition's animations end at span. Every later sample belongs
        // to the destination page alone.
        if time > span + 0.001 {
            samplesAfterEnd += 1
            if top.map({ ObjectIdentifier($0) }) != destination { departedSeenAfterEnd += 1 }
        }
    }

    private func edit(_ key: String, _ value: String) {
        guard let field = host.content.findComponent(key) as? BrandEditor else { return }
        (field.editor as? UITextField)?.text = value
        (field.editor as? UITextView)?.text = value
        field.updated(value)
    }

    // A transition step: start it, sample through its end, then judge it.
    private func transition(_ name: String, sheet: Bool, wait: Double = 0, _ action: @escaping () -> Void) {
        steps.append((name, {
            self.stepName = name
            self.departed = self.host.content.map { ObjectIdentifier($0) }
            self.destination = self.departed
            self.span = (sheet ? S.time("sheet") : S.time("push")) + wait
            self.departedSeenAfterEnd = 0
            self.samplesAfterEnd = 0
            self.stepStart = CACurrentMediaTime()
            action()
            self.sampling = true
        }, 0))
        steps.append(("judge " + name, {}, 0))
    }

    private func pause(_ seconds: Double, _ action: @escaping () -> Void = {}) {
        steps.append(("pause", action, seconds))
    }

    private func judge(_ name: String) {
        sampling = false
        let ok = departedSeenAfterEnd == 0 && samplesAfterEnd >= 20 && host.page == "list"
        passed = passed && ok
        report += "\(ok ? "PASS" : "FAIL") \(name): \(departedSeenAfterEnd) of \(samplesAfterEnd) samples after the end show another page\n"
    }

    // Starts and ends on the list.
    private func sequence(_ look: String) {
        pause(1.2) { self.host.send("open", "1") }
        transition("\(look) back", sheet: false) { self.host.send("cancel") }
        pause(1.2) { self.host.send("add") }
        transition("\(look) cancel", sheet: true) { self.host.send("cancel") }
        pause(1.2) { self.host.send("add") }
        pause(0.8) {
            self.edit("name", "Pip")
            self.host.send("species", "Rabbit")
        }
        pause(0.4) { self.host.send("age", "3") }
        pause(0.4) { self.host.send("group", "2") }
        pause(0.4) { self.host.send("person", "") }
        pause(0.4) { self.edit("notes", "Curious Dutch rabbit.") }
        pause(0.4)
        // Save renders after the press, busy and success phases.
        let hold = S.time("press") + S.time("busy") + S.time("success")
        transition("\(look) save", sheet: true, wait: hold) { self.host.send("save") }
        pause(1.2)
        transition("\(look) tab", sheet: false) { self.host.send("filter", "1") }
        pause(1.0)
        transition("\(look) tab back", sheet: false) { self.host.send("filter", "0") }
    }

    func run() {
        sequence("light")
        pause(1.2) { self.host.send("theme") }
        sequence("dark")
        link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link?.add(to: .main, forMode: .common)
        observeCommits()
        advance(0)
    }

    private func advance(_ index: Int) {
        guard index < steps.count else {
            link?.invalidate()
            if let commits { CFRunLoopRemoveObserver(CFRunLoopGetMain(), commits, .commonModes) }
            try? Data(frames.utf8).write(to: folder.appendingPathComponent("frames.csv"))
            try? Data(report.utf8).write(to: folder.appendingPathComponent("flicker.txt"))
            try? Data((passed ? "ok" : "failed").utf8).write(to: folder.appendingPathComponent("done"))
            return
        }
        let (name, action, delay) = steps[index]
        if name.hasPrefix("judge ") {
            judge(String(name.dropFirst(6)))
            advance(index + 1)
            return
        }
        if name == "pause" {
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.advance(index + 1) }
            return
        }
        action()
        // Sample through the end and well past it.
        DispatchQueue.main.asyncAfter(deadline: .now() + span + 0.6 + delay) { self.advance(index + 1) }
    }
}
