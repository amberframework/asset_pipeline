// BusyIndicatorTests — the busy-indicator effects (BUILD_PLAN C4): each
// loop's layers, animation and token timing, its Reduce Motion form, the
// busy trigger with its hold-busy-min floor, and that each effect leaves
// nothing behind when it detaches or its layer goes away.

import XCTest
import QuartzCore
#if canImport(AppKit)
import AppKit
#endif
@testable import AssetPipelineSwiftKit

final class BusyIndicatorTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // Motion cases must not depend on the runner's accessibility settings.
        APSKEffectEnvironment.reduceMotionOverride = false
    }

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    private func hostLayer(width: CGFloat = 200, height: CGFloat = 20, cornerRadius: CGFloat = 10) -> CALayer {
        let layer = CALayer()
        layer.frame = CGRect(x: 0, y: 0, width: width, height: height)
        layer.cornerRadius = cornerRadius
        layer.backgroundColor = CGColor(red: 0.13, green: 0.77, blue: 0.37, alpha: 1)
        return layer
    }

    private func pointer(_ layer: CALayer) -> UnsafeMutableRawPointer {
        Unmanaged.passUnretained(layer).toOpaque()
    }

    private func loopState(_ layer: CALayer, _ name: String) -> Int32 {
        name.withCString { apskEffectBusyLoopState(pointer(layer), $0) }
    }

    /// A loop clock and scheduler the test moves by hand.
    private final class ManualTime {
        var now: CFTimeInterval = 100
        var scheduled: [(at: CFTimeInterval, work: DispatchWorkItem)] = []

        func install(on loop: APSKBusyLoop) {
            loop.clock = { [unowned self] in self.now }
            loop.scheduleAfter = { [unowned self] delay, work in self.scheduled.append((self.now + delay, work)) }
        }

        func advance(to time: CFTimeInterval) {
            now = time
            let due = scheduled.filter { $0.at <= time }
            scheduled.removeAll { $0.at <= time }
            for entry in due where !entry.work.isCancelled { entry.work.perform() }
        }
    }

    // MARK: Sweeping shimmer

    func testShimmerSweepsTheBandOnceEveryShimmerLoop() throws {
        let layer = hostLayer()
        let shimmer = APSKSweepingShimmer(period: AssetPipelineMotion.loopShimmer, bandWidthFraction: 0.3, trigger: .whileShown, holdBusyMin: AssetPipelineMotion.holdBusyMin)
        APSKEffectHost.attach(shimmer, named: "sweeping-shimmer", to: layer)
        let band = try XCTUnwrap(shimmer.bandLayer)
        let group = try XCTUnwrap(band.animation(forKey: APSKSweepingShimmer.animationKey) as? CAAnimationGroup)
        XCTAssertEqual(group.duration, 1.2, accuracy: 1e-9)
        XCTAssertEqual(group.repeatCount, .infinity)
        XCTAssertFalse(band.isHidden)
        XCTAssertEqual(band.locations?.map(\.doubleValue) ?? [], [0.35, 0.5, 0.65], accuracy: 1e-9)
        XCTAssertEqual(loopState(layer, "sweeping-shimmer"), 1)
        // The clip takes the host's corners, so the band stays inside them.
        let clip = try XCTUnwrap(band.superlayer)
        XCTAssertTrue(clip.masksToBounds)
        XCTAssertEqual(clip.cornerRadius, 10)
        XCTAssertEqual(clip.frame, layer.bounds)
    }

    func testShimmerStopsUnderReduceMotion() throws {
        APSKEffectEnvironment.reduceMotionOverride = true
        let layer = hostLayer()
        let shimmer = APSKSweepingShimmer(period: 1.2, bandWidthFraction: 0.3, trigger: .whileShown, holdBusyMin: 0.3)
        APSKEffectHost.attach(shimmer, named: "sweeping-shimmer", to: layer)
        let band = try XCTUnwrap(shimmer.bandLayer)
        XCTAssertNil(band.animation(forKey: APSKSweepingShimmer.animationKey))
        XCTAssertTrue(band.isHidden)
        XCTAssertEqual(loopState(layer, "sweeping-shimmer"), 0)
        // Turning Reduce Motion off starts it again.
        APSKEffectEnvironment.reduceMotionOverride = false
        XCTAssertEqual(loopState(layer, "sweeping-shimmer"), 1)
    }

    func testABusyLoopWaitsForBusyAndHoldsAtLeastHoldBusyMin() throws {
        let layer = hostLayer()
        let shimmer = APSKSweepingShimmer(period: 1.2, bandWidthFraction: 0.3, trigger: .whileBusy, holdBusyMin: AssetPipelineMotion.holdBusyMin)
        APSKEffectHost.attach(shimmer, named: "sweeping-shimmer", to: layer)
        let loop = try XCTUnwrap(shimmer.loop)
        let time = ManualTime()
        time.install(on: loop)
        XCTAssertEqual(loopState(layer, "sweeping-shimmer"), 0, "a busy loop is still until busy")

        APSKEffectHost.apply(state: .pending, to: layer)
        XCTAssertFalse(loop.isRunning)
        APSKEffectHost.apply(state: .busy, to: layer)
        XCTAssertTrue(loop.isRunning)

        // The work ends 90 ms into busy: the loop stays up until 300 ms.
        time.advance(to: 100.09)
        APSKEffectHost.apply(state: .success, to: layer)
        XCTAssertTrue(loop.isRunning)
        XCTAssertTrue(loop.hasPendingStop)
        time.advance(to: 100.299)
        XCTAssertTrue(loop.isRunning)
        time.advance(to: 100.3)
        XCTAssertFalse(loop.isRunning)
        XCTAssertNil(shimmer.bandLayer?.animation(forKey: APSKSweepingShimmer.animationKey))
    }

    func testABusyLoopThatRanPastTheHoldStopsAtOnce() throws {
        let layer = hostLayer()
        let shimmer = APSKSweepingShimmer(period: 1.2, bandWidthFraction: 0.3, trigger: .whileBusy, holdBusyMin: 0.3)
        APSKEffectHost.attach(shimmer, named: "sweeping-shimmer", to: layer)
        let loop = try XCTUnwrap(shimmer.loop)
        let time = ManualTime()
        time.install(on: loop)
        APSKEffectHost.apply(state: .busy, to: layer)
        time.advance(to: 101.5)
        APSKEffectHost.apply(state: .error, to: layer)
        XCTAssertFalse(loop.isRunning)
        XCTAssertFalse(loop.hasPendingStop)
    }

    func testBusyAgainDuringTheHoldKeepsTheLoopRunning() throws {
        let layer = hostLayer()
        let shimmer = APSKSweepingShimmer(period: 1.2, bandWidthFraction: 0.3, trigger: .whileBusy, holdBusyMin: 0.3)
        APSKEffectHost.attach(shimmer, named: "sweeping-shimmer", to: layer)
        let loop = try XCTUnwrap(shimmer.loop)
        let time = ManualTime()
        time.install(on: loop)
        APSKEffectHost.apply(state: .busy, to: layer)
        time.advance(to: 100.1)
        APSKEffectHost.apply(state: .rest, to: layer)
        APSKEffectHost.apply(state: .busy, to: layer)
        time.advance(to: 101)
        XCTAssertTrue(loop.isRunning)
        XCTAssertFalse(loop.hasPendingStop)
    }

    func testDetachingTheShimmerRemovesItsLayers() {
        let layer = hostLayer()
        APSKEffectHost.attach(APSKSweepingShimmer(period: 1.2, bandWidthFraction: 0.3, trigger: .whileShown, holdBusyMin: 0.3), named: "sweeping-shimmer", to: layer)
        XCTAssertEqual(layer.sublayers?.count, 1)
        APSKEffectHost.detachAll(from: layer)
        XCTAssertTrue(layer.sublayers?.isEmpty ?? true)
        XCTAssertEqual(loopState(layer, "sweeping-shimmer"), -1)
    }

    // MARK: Flowing gradient

    func testFlowingGradientRepeatsItsColorsSoTheLoopHasNoSeam() throws {
        let layer = hostLayer(width: 320, height: 4, cornerRadius: 2)
        let colors = [CGColor(red: 0.26, green: 0.52, blue: 0.96, alpha: 1), CGColor(red: 0.98, green: 0.67, blue: 0, alpha: 1)]
        let flow = APSKFlowingGradient(period: AssetPipelineMotion.loopFlow, colors: colors, trigger: .whileShown, holdBusyMin: 0.3)
        APSKEffectHost.attach(flow, named: "flowing-gradient", to: layer)
        let gradient = try XCTUnwrap(flow.gradientLayer)
        XCTAssertEqual(gradient.colors?.count, 5)
        XCTAssertEqual(gradient.startPoint, CGPoint(x: 0, y: 0.5))
        XCTAssertEqual(gradient.endPoint, CGPoint(x: 6, y: 0.5))
        let group = try XCTUnwrap(gradient.animation(forKey: APSKFlowingGradient.animationKey) as? CAAnimationGroup)
        XCTAssertEqual(group.duration, 2.0, accuracy: 1e-9)
        let moves = try XCTUnwrap(group.animations as? [CABasicAnimation])
        // Three host widths per period: half the six-width gradient, one set of colors.
        XCTAssertEqual(moves.map { $0.toValue as? CGPoint }, [CGPoint(x: -3, y: 0.5), CGPoint(x: 3, y: 0.5)])
        // The feathered ends are a mask on the clip, the clip's size.
        let clip = try XCTUnwrap(gradient.superlayer)
        let mask = try XCTUnwrap(clip.mask as? CAGradientLayer)
        XCTAssertEqual(mask.frame, CGRect(x: 0, y: 0, width: 320, height: 4))
        XCTAssertEqual(mask.locations?.map(\.doubleValue) ?? [], [0, 0.15, 0.85, 1], accuracy: 1e-9)
    }

    func testFlowingGradientStandsStillUnderReduceMotion() throws {
        APSKEffectEnvironment.reduceMotionOverride = true
        let layer = hostLayer(width: 320, height: 4, cornerRadius: 2)
        let flow = APSKFlowingGradient(period: 2, colors: [CGColor(gray: 0, alpha: 1), CGColor(gray: 1, alpha: 1)], trigger: .whileShown, holdBusyMin: 0.3)
        APSKEffectHost.attach(flow, named: "flowing-gradient", to: layer)
        let gradient = try XCTUnwrap(flow.gradientLayer)
        XCTAssertNil(gradient.animation(forKey: APSKFlowingGradient.animationKey))
        XCTAssertFalse(gradient.isHidden, "the still gradient stays on screen")
    }

    // MARK: Pulse ring

    func testPulseRingGrowsAFadingCopyOfTheDot() throws {
        let layer = hostLayer(width: 10, height: 10, cornerRadius: 5)
        let easeOut = AssetPipelineMotion.easeOut.timingFunction
        let pulse = APSKPulseRing(period: AssetPipelineMotion.loopPulse, ringScale: 2.4, timing: easeOut, trigger: .whileShown, holdBusyMin: 0.3)
        APSKEffectHost.attach(pulse, named: "pulse-ring", to: layer)
        let ring = try XCTUnwrap(pulse.ringLayer)
        XCTAssertEqual(ring.backgroundColor, layer.backgroundColor)
        XCTAssertEqual(ring.cornerRadius, 5)
        XCTAssertEqual(ring.opacity, 0, "the ring shows only while it animates")
        let group = try XCTUnwrap(ring.animation(forKey: APSKPulseRing.animationKey) as? CAAnimationGroup)
        XCTAssertEqual(group.duration, 1.8, accuracy: 1e-9)
        XCTAssertEqual(group.timingFunction, easeOut)
        let parts = try XCTUnwrap(group.animations as? [CABasicAnimation])
        XCTAssertEqual(parts.map(\.keyPath), ["transform.scale", "opacity"])
        XCTAssertEqual(parts[0].toValue as? Double, 2.4)
        XCTAssertEqual(parts[1].fromValue as? Double, 0.7)
    }

    #if canImport(AppKit)
    func testPulseRingLetsItsRingGrowPastAClippingViewAndRestoresItsClipping() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        view.wantsLayer = true
        view.clipsToBounds = true
        guard let layer = view.layer else { return XCTFail("the view has no layer") }
        let pulse = APSKPulseRing(period: AssetPipelineMotion.loopPulse, ringScale: 2.4, timing: AssetPipelineMotion.easeOut.timingFunction, trigger: .whileShown, holdBusyMin: 0.3)
        APSKEffectHost.attach(pulse, named: "pulse-ring", to: layer)
        XCTAssertFalse(view.clipsToBounds, "a clipped ring never shows past the dot")
        XCTAssertFalse(layer.masksToBounds)
        APSKEffectHost.detach(named: "pulse-ring", from: layer)
        XCTAssertTrue(view.clipsToBounds, "detaching gives the view back its clipping")
    }
    #endif

    func testPulseRingTakesItsColorWhenGivenOne() throws {
        let layer = hostLayer(width: 28, height: 28, cornerRadius: 0)
        layer.backgroundColor = CGColor(red: 0, green: 0, blue: 0, alpha: 0)
        let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        let pulse = APSKPulseRing(period: AssetPipelineMotion.loopPulse, ringScale: 2.4, timing: AssetPipelineMotion.easeOut.timingFunction, trigger: .whileShown, holdBusyMin: 0.3, color: red)
        APSKEffectHost.attach(pulse, named: "pulse-ring", to: layer)
        let ring = try XCTUnwrap(pulse.ringLayer)
        XCTAssertEqual(ring.backgroundColor, red, "a host with a clear fill still sends out a visible ring")
    }

    func testPulseRingStopsUnderReduceMotion() throws {
        APSKEffectEnvironment.reduceMotionOverride = true
        let layer = hostLayer(width: 10, height: 10, cornerRadius: 5)
        let pulse = APSKPulseRing(period: 1.8, ringScale: 2.4, timing: CAMediaTimingFunction(name: .easeOut), trigger: .whileShown, holdBusyMin: 0.3)
        APSKEffectHost.attach(pulse, named: "pulse-ring", to: layer)
        XCTAssertNil(pulse.ringLayer?.animation(forKey: APSKPulseRing.animationKey))
        XCTAssertEqual(loopState(layer, "pulse-ring"), 0)
    }

    func testEveryBusyEffectGoesAwayWithItsLayer() {
        weak var weakPulse: APSKPulseRing?
        weak var weakShimmer: APSKSweepingShimmer?
        weak var weakFlow: APSKFlowingGradient?
        weak var weakRing: APSKDotRing?
        weak var weakMarquee: APSKMarqueeScroll?
        weak var weakLayer: CALayer?
        autoreleasepool {
            let layer = hostLayer(width: 10, height: 10, cornerRadius: 5)
            weakLayer = layer
            let pulse = APSKPulseRing(period: 1.8, ringScale: 2.4, timing: CAMediaTimingFunction(name: .easeOut), trigger: .whileShown, holdBusyMin: 0.3)
            let shimmer = APSKSweepingShimmer(period: 1.2, bandWidthFraction: 0.3, trigger: .whileShown, holdBusyMin: 0.3)
            let flow = APSKFlowingGradient(period: 2, colors: [CGColor(gray: 0, alpha: 1), CGColor(gray: 1, alpha: 1)], trigger: .whileShown, holdBusyMin: 0.3)
            let ring = APSKDotRing(period: 1, dotCount: 8, dotDiameter: 3, color: CGColor(gray: 0.4, alpha: 1))
            let marquee = APSKMarqueeScroll(pace: 2.5)
            weakPulse = pulse
            weakShimmer = shimmer
            weakFlow = flow
            weakRing = ring
            weakMarquee = marquee
            APSKEffectHost.attach(pulse, named: "pulse-ring", to: layer)
            APSKEffectHost.attach(shimmer, named: "sweeping-shimmer", to: layer)
            APSKEffectHost.attach(flow, named: "flowing-gradient", to: layer)
            APSKEffectHost.attach(ring, named: "dot-ring", to: layer)
            APSKEffectHost.attach(marquee, named: "marquee-scroll", to: layer)
        }
        // Commit the implicit transaction and let autoreleased objects go.
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        XCTAssertNil(weakLayer)
        XCTAssertNil(weakPulse)
        XCTAssertNil(weakShimmer)
        XCTAssertNil(weakFlow)
        XCTAssertNil(weakRing)
        XCTAssertNil(weakMarquee)
    }

    // MARK: Dot ring

    func testDotRingDelaysEachCopyByOneStepOfTheSpin() throws {
        let layer = hostLayer(width: 28, height: 28, cornerRadius: 0)
        let ring = APSKDotRing(period: AssetPipelineMotion.loopSpin, dotCount: 8, dotDiameter: 4, color: CGColor(gray: 0.4, alpha: 1))
        APSKEffectHost.attach(ring, named: "dot-ring", to: layer)
        let replicator = try XCTUnwrap(ring.replicatorLayer)
        XCTAssertEqual(replicator.instanceCount, 8)
        XCTAssertEqual(replicator.instanceDelay, 0.125, accuracy: 1e-9)
        let dot = try XCTUnwrap(replicator.sublayers?.first)
        XCTAssertEqual(dot.frame, CGRect(x: 12, y: 0, width: 4, height: 4))
        let fade = try XCTUnwrap(dot.animation(forKey: APSKDotRing.animationKey) as? CABasicAnimation)
        XCTAssertEqual(fade.duration, 1.0, accuracy: 1e-9)
        XCTAssertEqual(fade.repeatCount, .infinity)
    }

    func testDotRingKeepsTurningUnderReduceMotion() throws {
        APSKEffectEnvironment.reduceMotionOverride = true
        let layer = hostLayer(width: 28, height: 28, cornerRadius: 0)
        let ring = APSKDotRing(period: 1, dotCount: 8, dotDiameter: 4, color: CGColor(gray: 0.4, alpha: 1))
        APSKEffectHost.attach(ring, named: "dot-ring", to: layer)
        XCTAssertNotNil(ring.replicatorLayer?.sublayers?.first?.animation(forKey: APSKDotRing.animationKey))
        XCTAssertEqual(loopState(layer, "dot-ring"), 1)
    }

    // MARK: Staggered entrance

    func testStaggeredEntranceStartsEachChildOneStepLater() throws {
        let layer = hostLayer(width: 200, height: 120, cornerRadius: 0)
        let children = (0..<4).map { _ in CALayer() }
        children.forEach(layer.addSublayer)
        let entrance = APSKStaggeredEntrance(step: AssetPipelineMotion.staggerStep, duration: AssetPipelineMotion.durationBase, offset: 8, timing: AssetPipelineMotion.easeOut.timingFunction)
        APSKEffectHost.attach(entrance, named: "staggered-entrance", to: layer)
        let groups = try children.map { try XCTUnwrap($0.animation(forKey: APSKStaggeredEntrance.animationKey) as? CAAnimationGroup) }
        for index in 1..<groups.count {
            XCTAssertEqual(groups[index].beginTime - groups[index - 1].beginTime, 0.030, accuracy: 1e-6)
        }
        XCTAssertEqual(groups[0].duration, 0.24, accuracy: 1e-9)
        XCTAssertEqual(groups[0].fillMode, .backwards)
        let move = try XCTUnwrap(groups[0].animations?.last as? CABasicAnimation)
        XCTAssertEqual(abs(move.fromValue as? Double ?? 0), 8)
    }

    func testStaggeredEntranceIsOneCrossFadeUnderReduceMotion() throws {
        APSKEffectEnvironment.reduceMotionOverride = true
        let layer = hostLayer(width: 200, height: 120, cornerRadius: 0)
        let children = (0..<3).map { _ in CALayer() }
        children.forEach(layer.addSublayer)
        APSKEffectHost.attach(APSKStaggeredEntrance(step: 0.03, duration: 0.24, offset: 8, timing: CAMediaTimingFunction(name: .easeOut)), named: "staggered-entrance", to: layer)
        let fades = try children.map { try XCTUnwrap($0.animation(forKey: APSKStaggeredEntrance.animationKey) as? CABasicAnimation) }
        XCTAssertEqual(Set(fades.map(\.keyPath)), ["opacity"])
        XCTAssertEqual(Set(fades.map(\.duration)), [0.15])
        XCTAssertEqual(Set(fades.map(\.beginTime)).count, 1, "every child fades in together")
    }

    // MARK: Marquee

    func testMarqueeMovesOneCopyAtTheMarqueePace() throws {
        let strip = hostLayer(width: 400, height: 28, cornerRadius: 0)
        let marquee = APSKMarqueeScroll(pace: AssetPipelineMotion.marqueePace)
        APSKEffectHost.attach(marquee, named: "marquee-scroll", to: strip)
        let slide = try XCTUnwrap(strip.animation(forKey: APSKMarqueeScroll.animationKey) as? CABasicAnimation)
        XCTAssertEqual(slide.keyPath, "transform.translation.x")
        XCTAssertEqual(slide.toValue as? Double, -200)
        XCTAssertEqual(slide.duration, 5.0, accuracy: 1e-9, "200 points at 100 points per 2.5 s")
        // A new width restarts the loop for the new copy width.
        strip.bounds = CGRect(x: 0, y: 0, width: 600, height: 28)
        let resized = try XCTUnwrap(strip.animation(forKey: APSKMarqueeScroll.animationKey) as? CABasicAnimation)
        XCTAssertEqual(resized.toValue as? Double, -300)
        XCTAssertEqual(resized.duration, 7.5, accuracy: 1e-9)
    }

    func testMarqueeSlidesOnePeriodOfAStripOfManyCopies() throws {
        // A window wider than one period gets more copies; the slide is still
        // one period, at the same 100 points per pace.
        let strip = hostLayer(width: 1200, height: 28, cornerRadius: 0)
        let marquee = APSKMarqueeScroll(pace: AssetPipelineMotion.marqueePace, copyCount: 4)
        APSKEffectHost.attach(marquee, named: "marquee-scroll", to: strip)
        let slide = try XCTUnwrap(strip.animation(forKey: APSKMarqueeScroll.animationKey) as? CABasicAnimation)
        XCTAssertEqual(slide.toValue as? Double, -300)
        XCTAssertEqual(slide.duration, 7.5, accuracy: 1e-9, "300 points at 100 points per 2.5 s")
        XCTAssertEqual(marquee.period, 300)
        XCTAssertEqual(APSKMarqueeScroll(pace: 2.5, copyCount: 1).copyCount, 2, "a seamless loop needs two copies at least")
    }

    func testMarqueeStandsStillUnderReduceMotion() {
        APSKEffectEnvironment.reduceMotionOverride = true
        let strip = hostLayer(width: 400, height: 28, cornerRadius: 0)
        APSKEffectHost.attach(APSKMarqueeScroll(pace: 2.5), named: "marquee-scroll", to: strip)
        XCTAssertNil(strip.animation(forKey: APSKMarqueeScroll.animationKey))
        XCTAssertEqual(loopState(strip, "marquee-scroll"), 0)
    }
}

private func XCTAssertEqual(_ lhs: [Double], _ rhs: [Double], accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(lhs.count, rhs.count, file: file, line: line)
    for (left, right) in zip(lhs, rhs) {
        XCTAssertEqual(left, right, accuracy: accuracy, file: file, line: line)
    }
}
