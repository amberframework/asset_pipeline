import AppKit
import QuartzCore

// Build together with AssetPipelineMotion.swift and DefaultMotion.swift.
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
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200),
                              styleMask: .borderless, backing: .buffered, defer: false)
        guard let view = window.contentView else { exit(1) }
        view.wantsLayer = true
        let layer = CALayer()
        layer.frame = view.bounds
        layer.backgroundColor = NSColor.controlAccentColor.cgColor
        view.layer!.addSublayer(layer)
        if screen != nil {
            window.orderBack(nil)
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
            print("\(name) at 50 ms = \(underway), at \(duration) s = \(final)")
            if !(underway > 0 && underway < 1 && final >= 0.99) { passed = false }
        }
        let intervals = zip(probe.times, probe.times.dropFirst()).map { $1 - $0 }
        guard !intervals.isEmpty else { print("No display ticks. Cannot certify FPS."); exit(1) }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        print("Display intervals in seconds", intervals)
        print("Display rate", 1 / average)
        if !passed || intervals.isEmpty || (intervals.max() ?? 1) > 1.0 / 60 + 0.0001 { exit(1) }
    }
}
