// Marquee — slides a strip that holds its content in equal copies to the
// left by one copy (one period: a copy and its trailing gap), on a loop, so
// the strip never shows a seam (survey row 05). The renderer gives the strip
// enough copies to cover its window across the whole loop. One repeating
// translation that the render server plays; it is set again only when the
// strip's width changes.

import Foundation
import QuartzCore

/// Moves the host (the strip, `copyCount` equal copies wide) left by one
/// period, `bounds.width / copyCount`, every `period / 100 × pace` seconds:
/// 100 points per `pace`. Reduce Motion leaves it still.
public final class APSKMarqueeScroll: APSKBusyLoopEffect {
    public static let animationKey = "apsk.marquee-scroll"
    /// The distance `pace` is measured over, in points.
    public static let paceDistance: Double = 100

    public let pace: CFTimeInterval
    /// How many equal copies the strip holds; one loop slides by one.
    public let copyCount: Int
    public private(set) var loop: APSKBusyLoop?
    /// The period (the slide distance) the running animation was built for.
    public private(set) var period: Double = 0

    private weak var strip: CALayer?
    private var observation: NSKeyValueObservation?

    public init(pace: CFTimeInterval, copyCount: Int = 2) {
        self.pace = pace
        self.copyCount = max(copyCount, 2)
    }

    /// One loop's length for a period `period` points wide.
    public func loopDuration(period: Double) -> CFTimeInterval {
        period / Self.paceDistance * pace
    }

    public func attach(to layer: CALayer) {
        strip = layer
        let loop = APSKBusyLoop(
            trigger: .whileShown,
            holdBusyMin: 0,
            start: { [weak self] in self?.startScrolling() },
            stop: { [weak self] in self?.stopScrolling() }
        )
        self.loop = loop
        loop.attached()
        // Laid out again only when the strip's size changes, never per frame.
        observation = layer.observe(\.bounds, options: [.new]) { [weak self] _, _ in
            guard let self, let loop = self.loop, loop.isRunning else { return }
            self.startScrolling()
        }
    }

    private func startScrolling() {
        guard let strip else { return }
        let slide = Double(strip.bounds.width) / Double(copyCount)
        guard slide > 0, slide != period else { return }
        period = slide
        let animation = APSKBusyLoop.repeating("transform.translation.x", from: 0.0, to: -slide, duration: loopDuration(period: slide))
        strip.add(animation, forKey: Self.animationKey)
    }

    private func stopScrolling() {
        strip?.removeAnimation(forKey: Self.animationKey)
        period = 0
    }

    public func detach() {
        observation?.invalidate()
        observation = nil
        loop?.detached()
        loop = nil
        strip = nil
    }
}

/// Attaches the marquee scroll to the strip's layer. `pace` is the time to
/// move 100 points (the `marquee-pace` token); `copyCount` is how many equal
/// copies the strip holds (at least 2). Main thread only.
@_cdecl("apsk_effect_marquee_scroll_attach")
public func apskEffectMarqueeScrollAttach(_ layerPointer: UnsafeMutableRawPointer, _ pace: Double, _ copyCount: Int32) {
    APSKEffectHost.attach(APSKMarqueeScroll(pace: pace, copyCount: Int(copyCount)), named: "marquee-scroll", to: APSKEffectHost.layer(from: layerPointer))
}
