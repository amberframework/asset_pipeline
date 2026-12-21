// EffectsTests — the native half of the effect seam (Effects/): one effect
// per name on a layer, states delivered to every effect, Reduce Motion
// changes reach attached effects, the layer builders, the bounds follower,
// and the spring numbers from the design guide (section 4.3).

import XCTest
import QuartzCore
@testable import AssetPipelineSwiftKit

final class EffectsTests: XCTestCase {

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    func testAttachingKeepsEffectsInOrderUnderTheirNames() {
        let layer = CALayer()
        APSKEffectHost.attach(APSKProbeEffect(), named: "first-probe", to: layer)
        APSKEffectHost.attach(APSKProbeEffect(), named: "second-probe", to: layer)
        XCTAssertEqual(APSKEffectHost.effectNames(on: layer), ["first-probe", "second-probe"])
        XCTAssertEqual(apskEffectCount(Unmanaged.passUnretained(layer).toOpaque()), 2)
    }

    func testAttachCallsTheEffectWithTheHostLayer() {
        let layer = CALayer()
        let probe = APSKProbeEffect()
        APSKEffectHost.attach(probe, named: "probe", to: layer)
        XCTAssertEqual(probe.attachCount, 1)
        XCTAssertTrue(probe.attachedLayer === layer)
    }

    func testAttachingTheSameNameAgainReplacesTheOldEffect() {
        let layer = CALayer()
        let first = APSKProbeEffect()
        let second = APSKProbeEffect()
        APSKEffectHost.attach(first, named: "probe", to: layer)
        APSKEffectHost.attach(second, named: "probe", to: layer)
        XCTAssertEqual(first.detachCount, 1)
        XCTAssertEqual(APSKEffectHost.effectNames(on: layer), ["probe"])
        XCTAssertTrue(APSKEffectHost.effect(named: "probe", on: layer) === second)
    }

    func testDetachRemovesOneEffectAndDetachAllRemovesEvery() {
        let layer = CALayer()
        let kept = APSKProbeEffect()
        let removed = APSKProbeEffect()
        APSKEffectHost.attach(kept, named: "kept", to: layer)
        APSKEffectHost.attach(removed, named: "removed", to: layer)
        APSKEffectHost.detach(named: "removed", from: layer)
        XCTAssertEqual(removed.detachCount, 1)
        XCTAssertEqual(APSKEffectHost.effectNames(on: layer), ["kept"])
        APSKEffectHost.detachAll(from: layer)
        XCTAssertEqual(kept.detachCount, 1)
        XCTAssertTrue(APSKEffectHost.effectNames(on: layer).isEmpty)
    }

    func testALayerWithNoEffectsReportsNone() {
        let layer = CALayer()
        XCTAssertTrue(APSKEffectHost.effectNames(on: layer).isEmpty)
        XCTAssertNil(APSKEffectHost.effect(named: "probe", on: layer))
        APSKEffectHost.apply(state: .busy, to: layer)
        APSKEffectHost.detachAll(from: layer)
    }

    func testStatesReachEveryEffectOnTheLayer() {
        let layer = CALayer()
        let first = APSKProbeEffect()
        let second = APSKProbeEffect()
        APSKEffectHost.attach(first, named: "first", to: layer)
        APSKEffectHost.attach(second, named: "second", to: layer)
        for state in [APSKEffectState.hover, .pressed, .busy, .success, .error, .revert, .rest] {
            APSKEffectHost.apply(state: state, to: layer)
            XCTAssertEqual(first.lastState, state)
            XCTAssertEqual(second.lastState, state)
        }
    }

    func testTheCEntryPointDeliversAStateOnTheMainThread() {
        let layer = CALayer()
        let probe = APSKProbeEffect()
        APSKEffectHost.attach(probe, named: "probe", to: layer)
        apskEffectApplyState(Unmanaged.passUnretained(layer).toOpaque(), APSKEffectState.success.rawValue)
        XCTAssertEqual(probe.lastState, .success)
        apskEffectApplyState(Unmanaged.passUnretained(layer).toOpaque(), 99)
        XCTAssertEqual(probe.lastState, .success)
    }

    func testStateRawValuesMatchCrystal() {
        let list: [APSKEffectState] = [.rest, .hover, .pressed, .focus, .disabled, .pending, .busy, .success, .error, .revert]
        XCTAssertEqual(list.map(\.rawValue), Array(0...9))
    }

    func testTheProbeEntryPointAttachesByName() {
        let layer = CALayer()
        let pointer = Unmanaged.passUnretained(layer).toOpaque()
        "probe-entry".withCString { apskEffectProbeAttach(pointer, $0) }
        XCTAssertEqual("probe-entry".withCString { apskEffectIsAttached(pointer, $0) }, 1)
        XCTAssertEqual("other".withCString { apskEffectIsAttached(pointer, $0) }, 0)
        apskEffectDetachAll(pointer)
        XCTAssertEqual(apskEffectCount(pointer), 0)
    }

    func testReduceMotionChangesReachAttachedEffects() {
        let layer = CALayer()
        let probe = APSKProbeEffect()
        APSKEffectHost.attach(probe, named: "probe", to: layer)
        APSKEffectEnvironment.reduceMotionOverride = true
        XCTAssertTrue(APSKEffectEnvironment.isReduceMotionOn)
        XCTAssertEqual(probe.reduceMotionChangeCount, 1)
        APSKEffectEnvironment.reduceMotionOverride = true
        XCTAssertEqual(probe.reduceMotionChangeCount, 1)
        APSKEffectEnvironment.reduceMotionOverride = false
        XCTAssertFalse(APSKEffectEnvironment.isReduceMotionOn)
        XCTAssertEqual(probe.reduceMotionChangeCount, 2)
    }

    func testTheDefaultReduceMotionResponseAttachesAgain() {
        final class CountingEffect: APSKEffect {
            var attachCount = 0
            var detachCount = 0
            func attach(to layer: CALayer) { attachCount += 1 }
            func detach() { detachCount += 1 }
        }
        let layer = CALayer()
        let effect = CountingEffect()
        APSKEffectHost.attach(effect, named: "counting", to: layer)
        APSKEffectEnvironment.reduceMotionOverride = true
        XCTAssertEqual(effect.detachCount, 1)
        XCTAssertEqual(effect.attachCount, 2)
    }

    func testTheReducedMotionCrossFadeIsOneHundredFiftyMilliseconds() {
        let transition = APSKEffectEnvironment.reducedMotionCrossFade()
        XCTAssertEqual(transition.type, .fade)
        XCTAssertEqual(transition.duration, 0.150, accuracy: 0.0001)
    }

    func testLayerBuildersSetTheirInputs() {
        let white = CGColor(gray: 1, alpha: 1)
        let gradient = APSKEffectLayers.gradientLayer(colors: [white, white], locations: [0, 1], kind: .conic)
        XCTAssertEqual(gradient.type, .conic)
        XCTAssertEqual(gradient.locations, [0, 1])
        XCTAssertTrue(gradient.actions?["bounds"] is NSNull)
        XCTAssertNil(gradient.action(forKey: "bounds"))

        let path = CGPath(rect: CGRect(x: 0, y: 0, width: 10, height: 10), transform: nil)
        let shape = APSKEffectLayers.shapeLayer(path: path, strokeColor: white, lineWidth: 2)
        XCTAssertEqual(shape.lineWidth, 2)
        XCTAssertEqual(shape.strokeEnd, 1)
        XCTAssertNil(shape.fillColor)

        let replicator = APSKEffectLayers.replicatorLayer(instanceCount: 3, instanceDelay: 0.03)
        XCTAssertEqual(replicator.instanceCount, 3)
        XCTAssertEqual(replicator.instanceDelay, 0.03, accuracy: 0.0001)
    }

    func testTheFollowerKeepsItsLayersTheSizeOfTheHost() {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 80, height: 32)
        let follower = APSKEffectLayerFollower()
        let effectLayer = CALayer()
        follower.add(effectLayer, to: host)
        XCTAssertEqual(effectLayer.frame, host.bounds)
        host.bounds = CGRect(x: 0, y: 0, width: 120, height: 44)
        XCTAssertEqual(effectLayer.frame.size, CGSize(width: 120, height: 44))
        follower.removeAll()
        XCTAssertNil(effectLayer.superlayer)
    }

    func testSpringsUseTheDesignGuideForm() {
        // spring-smooth: response 0.50 s, damping fraction 1.00.
        XCTAssertEqual(APSKEffectSpring.stiffness(response: 0.5), pow(2 * Double.pi / 0.5, 2), accuracy: 1e-9)
        XCTAssertEqual(APSKEffectSpring.damping(response: 0.5, dampingFraction: 1.0), 8 * Double.pi, accuracy: 1e-9)
        let snappy = APSKEffectSpring.animation(keyPath: "transform.scale", response: 0.3, dampingFraction: 0.85)
        XCTAssertEqual(snappy.mass, 1)
        XCTAssertEqual(Double(snappy.stiffness), 438.65, accuracy: 0.01)
        XCTAssertEqual(Double(snappy.damping), 35.60, accuracy: 0.01)
        XCTAssertEqual(snappy.duration, snappy.settlingDuration)
    }
}

extension EffectsTests {
    func testRevealCapsDelayAndRemovesItUnderReduceMotion() {
        for (index, delay): (UInt32, Double) in [(0, 0), (1, 0.03), (5, 0.15), (6, 0.15), (.max, 0.15)] {
            let regular = APSKReveal.fade(position: index, reduced: false, now: 10)
            XCTAssertEqual(regular.beginTime, 10 + delay, accuracy: 0.00001)
            XCTAssertEqual(regular.duration, 0.15)
            let reduced = APSKReveal.fade(position: index, reduced: true, now: 10)
            XCTAssertEqual(reduced.beginTime, 10)
            XCTAssertEqual(reduced.duration, 0.15)
            XCTAssertEqual(reduced.keyPath, "opacity")
        }
    }
}
