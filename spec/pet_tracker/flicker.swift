#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// Drives the real host through each route change and samples every display
// frame and every commit. Around the end of a transition only the destination
// root may be the topmost visible page at the center of the route outlet.
// Sign-in also checks the departing page: once it starts to fade it never
// becomes more opaque, and its button shows the success face until the page
// is gone. A theme change must recolor every visible view in one commit.
@MainActor final class FlickerSpec: NSObject {
    typealias S = ComponentStyle
    typealias View = APSKPlatformView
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
    private var expectedPage = "list"
    private var departed: ObjectIdentifier?
    private var destination: ObjectIdentifier?
    private var departedSeenAfterEnd = 0
    private var samplesAfterEnd = 0
    private var sampling = false
    private var commits: CFRunLoopObserver?

    // Sign-in: the departing page and its submit button.
    private weak var departingPage: View?
    private weak var submitButton: BrandButton?
    private var lowestOpacity: CGFloat = 1
    private var opacityRises = 0
    private var restingFaces = 0
    private var sawSuccess = false

    // Theme: the color signature of each visible view, by sample.
    private var themeStep = false
    private var signatures = [ObjectIdentifier: String]()
    private var changeSamples = [ObjectIdentifier: [Int]]()
    private var history = [ObjectIdentifier: [String]]()
    private var sampleIndex = 0

    init(_ host: Host) {
        self.host = host
        #if os(macOS)
            folder = URL(fileURLWithPath: host.environment["PET_FLICKER"] ?? NSTemporaryDirectory())
        #else
            folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("flicker")
        #endif
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        super.init()
    }

    private var outlet: View? { host.chrome?.findComponent("route") }

    private func label(_ view: View?) -> String {
        guard let view else { return "none" }
        let id = ObjectIdentifier(view)
        if id == departed { return "departed" }
        if id == destination { return "destination" }
        return "other"
    }

    private func shown(_ view: View) -> Bool {
        #if os(macOS)
            return !view.isHidden && view.alphaValue > 0
        #else
            return !view.isHidden
        #endif
    }

    // The opacity the display gives a view: its presented opacity times
    // that of every ancestor, or zero when any of them is hidden.
    private func displayedOpacity(_ view: View) -> CGFloat {
        var opacity: CGFloat = 1
        var current: View? = view
        while let node = current {
            if !shown(node) { return 0 }
            let layer = node.componentLayer.presentation() ?? node.componentLayer
            opacity *= CGFloat(layer.opacity)
            current = node.superview
        }
        return opacity
    }

    // The page the display shows at the outlet's center: the last subview
    // whose presentation layer is visible there.
    private func topmost() -> View? {
        guard let outlet else { return nil }
        let center = CGPoint(x: outlet.bounds.midX, y: outlet.bounds.midY)
        // The display stacks siblings by z position, then by order.
        let stacked = outlet.subviews.enumerated().sorted {
            ($0.element.componentLayer.zPosition, $0.offset) > ($1.element.componentLayer.zPosition, $1.offset)
        }.map(\.element)
        for view in stacked where shown(view) {
            let layer = view.componentLayer.presentation() ?? view.componentLayer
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
            let layer = old.componentLayer.presentation() ?? old.componentLayer
            departedState = String(
                format: "hidden=%d tx=%.1f ty=%.1f animations=%d", shown(old) ? 0 : 1,
                layer.transform.m41, layer.transform.m42, old.componentLayer.animationKeys()?.count ?? 0)
        }
        if let page = departingPage {
            let opacity = displayedOpacity(page)
            let phase = submitButton?.phase ?? "gone"
            if phase == "success" { sawSuccess = true }
            if opacity > lowestOpacity + 0.02 { opacityRises += 1 }
            lowestOpacity = min(lowestOpacity, opacity)
            if sawSuccess && opacity > 0.01 && phase != "success" { restingFaces += 1 }
            departedState = String(format: "opacity=%.3f phase=%@", opacity, phase)
        }
        if themeStep { recordColors() }
        frames += String(format: "%@,%@,%.4f,%@,%@\n", stepName, kind, time, label(top), departedState)
        // The transition's animations end at span. Every later sample belongs
        // to the destination page alone.
        if time > span + 0.001 {
            samplesAfterEnd += 1
            var stray = top.map({ ObjectIdentifier($0) }) != destination
            if let page = departingPage, displayedOpacity(page) > 0.01 { stray = true }
            if stray { departedSeenAfterEnd += 1 }
        }
    }

    // A view's colors: the background the display shows behind its content,
    // which is the nearest opaque layer background at or above it, and the
    // appearance it draws in.
    private func signature(_ view: View) -> String {
        var parts = [String]()
        var current: View? = view
        while let node = current {
            if let color = node.componentLayer.backgroundColor, color.alpha > 0.99,
                let srgb = color.converted(
                    to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
                let rgba = srgb.components
            {
                parts.append(rgba.map { String(format: "%.2f", $0) }.joined(separator: "/"))
                break
            }
            current = node.superview
        }
        #if os(macOS)
            parts.append(view.effectiveAppearance.name.rawValue)
        #else
            parts.append("\(view.traitCollection.userInterfaceStyle.rawValue)")
        #endif
        return parts.joined(separator: " ")
    }

    private func recordColors() {
        sampleIndex += 1
        func walk(_ view: View) {
            guard shown(view) else { return }
            let id = ObjectIdentifier(view)
            let now = signature(view)
            if let before = signatures[id], before != now {
                changeSamples[id, default: []].append(sampleIndex)
                if history[id] == nil {
                    let surface = (view as? BrandSurface).map { "fill=\($0.fill)" } ?? ""
                    let route = host.content === view ? " current page" : ""
                    history[id] = ["\(type(of: view)) \(view.componentID) \(surface)\(route) in \(type(of: view.superview!))", before]
                }
                history[id]?.append("\(sampleIndex): \(now)")
            }
            signatures[id] = now
            for child in view.subviews { walk(child) }
        }
        walk(host.frame)
    }

    private func edit(_ key: String, _ value: String) {
        guard let field = host.content.findComponent(key) as? BrandEditor else { return }
        field.updated(value)
    }

    private func reset() {
        departedSeenAfterEnd = 0
        samplesAfterEnd = 0
        departingPage = nil
        submitButton = nil
        lowestOpacity = 1
        opacityRises = 0
        restingFaces = 0
        sawSuccess = false
        themeStep = false
        signatures.removeAll()
        changeSamples.removeAll()
        history.removeAll()
        sampleIndex = 0
    }

    // A transition step: start it, sample through its end, then judge it.
    private func transition(
        _ name: String, span seconds: Double, page: String = "list", _ action: @escaping () -> Void
    ) {
        steps.append((name, {
            self.reset()
            self.stepName = name
            self.expectedPage = page
            self.departed = self.host.content.map { ObjectIdentifier($0) }
            self.destination = self.departed
            self.span = seconds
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
        var ok = departedSeenAfterEnd == 0 && samplesAfterEnd >= 20 && host.page == expectedPage
        var detail = "\(departedSeenAfterEnd) of \(samplesAfterEnd) samples after the end show another page"
        if name.hasSuffix("sign in") {
            ok = ok && sawSuccess && opacityRises == 0 && restingFaces == 0
            detail += ", \(opacityRises) samples where the departing page grew more opaque"
            detail += ", \(restingFaces) visible samples without the success face"
        }
        if name.hasSuffix("theme") {
            let changed = changeSamples.values
            let repeated = changed.filter { $0.count > 1 }.count
            let moments = Set(changed.compactMap(\.first)).count
            ok = ok && repeated == 0 && moments == 1 && changed.count >= 10
            for (id, samples) in changeSamples where samples.count > 1 {
                frames += "\(name),recolored,\(history[id]?.joined(separator: " -> ") ?? "")\n"
            }
            detail += ", \(changed.count) views recolored in \(moments) commits, \(repeated) recolored more than once"
        }
        passed = passed && ok
        report += "\(ok ? "PASS" : "FAIL") \(name): \(detail)\n"
    }

    // Starts and ends on the list.
    private func sequence(_ look: String) {
        let push = S.time("push")
        let sheet = S.time("sheet")
        pause(1.2) { self.host.send("open", "1") }
        transition("\(look) back", span: push) { self.host.send("cancel") }
        pause(1.2) { self.host.send("add") }
        transition("\(look) cancel", span: sheet) { self.host.send("cancel") }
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
        transition("\(look) save", span: sheet + hold) { self.host.send("save") }
        pause(1.2)
        transition("\(look) tab", span: push) { self.host.send("filter", "1") }
        pause(1.0)
        transition("\(look) tab back", span: push) { self.host.send("filter", "0") }
    }

    // Starts on the sign-in page and ends on the list.
    private func signIn(_ look: String) {
        let hold = S.time("press") + S.time("busy") + S.time("success")
        transition("\(look) sign in", span: hold + S.time("resolve") * 1.5, page: "loading") {
            self.departingPage = self.host.content
            self.submitButton = self.host.content.findComponent("signin") as? BrandButton
            self.host.send("signin")
        }
        // The loading page resolves into the list on its own.
        pause(2.0)
    }

    // A theme change on the list. The page stays; every color changes.
    private func theme(_ look: String) {
        transition("\(look) theme", span: S.time("theme")) {
            self.themeStep = true
            self.recordColors()
            self.host.send("theme")
        }
    }

    func run() {
        signIn("light")
        sequence("light")
        theme("to dark")
        sequence("dark")
        pause(1.2) { self.host.send("signout") }
        signIn("dark")
        theme("to light")
        #if os(macOS)
            link = host.frame.displayLink(target: self, selector: #selector(tick(_:)))
        #else
            link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        #endif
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
            #if os(macOS)
                if host.environment["PET_FLICKER_QUIT"] != nil { NSApp.terminate(nil) }
            #endif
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
