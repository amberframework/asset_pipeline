// Marquee — slides a strip that holds its content twice to the left by half
// its width, on a loop, so the strip never shows a seam (survey row 05). One
// repeating translation that the render server plays; it is set again only
// when the strip's width changes.

import Foundation
import QuartzCore

/// Moves the host (the strip) left by half its width every
/// `width / 2 / 100 × pace` seconds: 100 points per `pace`. Reduce Motion
/// leaves it still.
public final class APSKMarqueeScroll: APSKBusyLoopEffect {
    public static let animationKey = "apsk.marquee-scroll"
    /// The distance `pace` is measured over, in points.
    public static let paceDistance: Double = 100

    public let pace: CFTimeInterval
    public private(set) var loop: APSKBusyLoop?
    /// The copy width the running animation was built for.
    public private(set) var copyWidth: Double = 0

    private weak var strip: CALayer?
    private var observation: NSKeyValueObservation?

    public init(pace: CFTimeInterval) {
        self.pace = pace
    }

    /// One loop's length for a copy `copyWidth` points wide.
    public func loopDuration(copyWidth: Double) -> CFTimeInterval {
        copyWidth / Self.paceDistance * pace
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
        let half = Double(strip.bounds.width) / 2
        guard half > 0, half != copyWidth else { return }
        copyWidth = half
        let slide = APSKBusyLoop.repeating("transform.translation.x", from: 0.0, to: -half, duration: loopDuration(copyWidth: half))
        strip.add(slide, forKey: Self.animationKey)
    }

    private func stopScrolling() {
        strip?.removeAnimation(forKey: Self.animationKey)
        copyWidth = 0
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
/// move 100 points (the `marquee-pace` token). Main thread only.
@_cdecl("apsk_effect_marquee_scroll_attach")
public func apskEffectMarqueeScrollAttach(_ layerPointer: UnsafeMutableRawPointer, _ pace: Double) {
    APSKEffectHost.attach(APSKMarqueeScroll(pace: pace), named: "marquee-scroll", to: APSKEffectHost.layer(from: layerPointer))
}
