import AppKit
import QuartzCore

// Compile alongside the SwiftKit source files to exercise the shipped controls.
// Sample real presentation values and display ticks, never a sleep-loop FPS.
@main
@MainActor
final class Presentation {
    private var times: [Double] = []
    @objc func frame(_ link: CADisplayLink) { times.append(link.timestamp) }

    static func main() {
        _ = NSApplication.shared
        let probe = Presentation()
        let screen = NSScreen.main
        let link = screen?.displayLink(target: probe, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
        defer { link?.invalidate() }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 240),
                              styleMask: .borderless, backing: .buffered, defer: false)
        guard let view = window.contentView else { exit(1) }
        view.wantsLayer = true
        let layer = CALayer()
        layer.frame = view.bounds
        layer.backgroundColor = NSColor.controlAccentColor.cgColor
        view.layer!.addSublayer(layer)
        let toggle = APSKDrawnSwitch()
        let choice = APSKAppKitSegmentedControl(segments: ["Repair", "Build", "Inspect"],
                                                 selected: 0, style: .gliding, accessibilityName: "Job")
        let field = APSKFloatingLabelField(label: "Name", text: "", isSecure: false,
                                            errorMessage: nil, timing: .tokens)
        choice.reducesMotion = { false }
        field.reducesMotion = { false }
        choice.setFrameOrigin(CGPoint(x: 0, y: 45))
        field.setFrameOrigin(CGPoint(x: 0, y: 112))
        view.addSubview(toggle)
        view.addSubview(choice)
        view.addSubview(field)
        guard let indicator = choice.indicator else { exit(1) }
        if screen != nil {
            window.orderBack(nil)
            window.makeFirstResponder(nil)
            field.focusDidChange(false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            probe.times.removeAll()
        }
        defer { window.orderOut(nil) }
        CATransaction.flush()
        let regular = APSKDefaultMotion.replacement(reduced: false)
        let reduced = APSKDefaultMotion.replacement(reduced: true)
        precondition(regular.type == .push && reduced.type == .fade)
        precondition(AssetPipelineMotion.durationInstant <= 0.100)
        precondition(reduced.duration == 0.150)
        var passed = true
        var samples = [String]()
        for (name, duration) in [("press", AssetPipelineMotion.durationInstant),
                                 ("selection", AssetPipelineMotion.durationFast),
                                 ("screen", regular.duration), ("reduced", reduced.duration)] {
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = 0.0
            animation.toValue = 1.0
            animation.timingFunction = name == "press" ? AssetPipelineMotion.easeOut.timingFunction : regular.timingFunction
            animation.duration = duration
            let start = CACurrentMediaTime()
            animation.beginTime = start
            layer.add(animation, forKey: "sample")
            CATransaction.flush()
            func sample(_ time: Double) -> Float {
                while CACurrentMediaTime() - start < time {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.001))
                }
                return layer.presentation()?.opacity ?? -1
            }
            let underway = sample(0.050)
            let final = sample(duration)
            samples.append("\(name) at 50 ms = \(underway), at \(duration) s = \(final)")
            if !(underway > 0 && underway < 1 && final >= 0.99) { passed = false }
        }
        // Measure the actual layer properties while all three controls
        // change in the same frame. Reading model values would pass jumps.
        typealias Values = (knob: CGFloat, pill: CGFloat, focus: CGFloat)
        func presentation() -> Values {
            (toggle.knobLayer.presentation()?.position.x ?? -1,
             indicator.layer.presentation()?.position.x ?? -1,
             -(field.labelLayer.presentation()?.transform.m42 ?? 1))
        }
        window.makeFirstResponder(nil)
        field.focusDidChange(false)
        CATransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(AssetPipelineMotion.durationFast))
        let before = presentation()
        let start = CACurrentMediaTime()
        toggle.setSwitchState(true, motion: .flip, reducesMotion: false)
        choice.select(2, notifies: false)
        field.focusDidChange(true)
        CATransaction.flush()
        let target: Values = (toggle.knobLayer.position.x, indicator.layer.position.x, -field.labelLayer.transform.m42)
        func capture(_ elapsed: Double) -> Values {
            while CACurrentMediaTime() - start < elapsed {
                RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            }
            return presentation()
        }
        let mid = capture(0.05)
        let fast = capture(AssetPipelineMotion.durationFast)
        let end = capture(AssetPipelineMotion.springSnappy.settleDuration)
        // Printing to the CI log can block the main thread. Finish sampling
        // before emitting any output, including the 50 ms diagnostics.
        link?.invalidate()
        for sample in samples { print(sample) }
        print("AppKit before", before, "50 ms", mid, "fast", fast, "settled", end, "target", target)
        for (a, b, c) in [(before.knob, mid.knob, target.knob), (before.pill, mid.pill, target.pill),
                          (before.focus, mid.focus, target.focus)] {
            if !(a >= 0 && a < b && b < c) { passed = false }
        }
        if abs(fast.focus - target.focus) > 0.1 || abs(end.knob - target.knob) > 0.1 ||
            abs(end.pill - target.pill) > 0.2 { passed = false }
        toggle.setSwitchState(false, motion: .flip, reducesMotion: true)
        guard toggle.knobLayer.animation(forKey: "position") == nil,
              let crossFade = toggle.contentLayer.animation(forKey: kCATransition) as? CATransition,
              crossFade.type == .fade, crossFade.duration == AssetPipelineMotion.durationReducedMotion
        else { print("Expected a reduced switch fade"); exit(1) }
        let intervals = zip(probe.times, probe.times.dropFirst()).map { $1 - $0 }
        guard !intervals.isEmpty else { print("No display ticks. Cannot certify FPS."); exit(1) }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        print("Display intervals in seconds", intervals)
        print("Display rate", 1 / average)
        if !passed || intervals.isEmpty || (intervals.max() ?? 1) > 1.0 / 60 + 0.0001 { exit(1) }
    }
}
