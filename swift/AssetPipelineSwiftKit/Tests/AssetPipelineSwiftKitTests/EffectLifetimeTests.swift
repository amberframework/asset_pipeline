// EffectLifetimeTests — the layer owns the effects attached to it: an
// effect, its stack and its bounds observer free with the layer (and with the
// NSView behind it), and the follower tracks the host's frame and a real
// view resize. Written from the PR #53 review's probes.

import XCTest
import QuartzCore
@testable import AssetPipelineSwiftKit

#if canImport(AppKit)
import AppKit
#endif

private final class FollowingEffect: APSKEffect {
    let follower = APSKEffectLayerFollower()
    let effectLayer = CALayer()

    func attach(to layer: CALayer) { follower.add(effectLayer, to: layer) }
    func detach() { follower.removeAll() }
}

final class EffectLifetimeTests: XCTestCase {

    /// Commits the implicit transaction and lets autoreleased objects go.
    private func drain() {
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    }

    func testAProbeEffectFreesWithItsLayer() {
        weak var weakEffect: APSKProbeEffect?
        weak var weakLayer: CALayer?
        autoreleasepool {
            let layer = CALayer()
            let effect = APSKProbeEffect()
            weakEffect = effect
            weakLayer = layer
            APSKEffectHost.attach(effect, named: "probe", to: layer)
        }
        drain()
        XCTAssertNil(weakLayer)
        XCTAssertNil(weakEffect)
    }

    func testAnObservingEffectFreesWithItsLayer() {
        weak var weakEffect: FollowingEffect?
        weak var weakLayer: CALayer?
        autoreleasepool {
            let layer = CALayer()
            let effect = FollowingEffect()
            weakEffect = effect
            weakLayer = layer
            APSKEffectHost.attach(effect, named: "following", to: layer)
        }
        drain()
        XCTAssertNil(weakLayer)
        XCTAssertNil(weakEffect)
    }

    func testTheFollowerTracksTheHostFrameSetter() {
        let host = CALayer()
        host.frame = CGRect(x: 0, y: 0, width: 80, height: 32)
        let follower = APSKEffectLayerFollower()
        let effectLayer = CALayer()
        follower.add(effectLayer, to: host)
        host.frame = CGRect(x: 5, y: 5, width: 120, height: 44)
        XCTAssertEqual(effectLayer.frame.size, CGSize(width: 120, height: 44))
    }

    #if canImport(AppKit)
    private func hostLayer(of view: NSView) throws -> CALayer {
        let pointer = try XCTUnwrap(apskEffectHostLayer(Unmanaged.passUnretained(view).toOpaque()))
        return APSKEffectHost.layer(from: pointer)
    }

    func testTheFollowerTracksAnNSViewResize() throws {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 32))
        let effect = FollowingEffect()
        APSKEffectHost.attach(effect, named: "following", to: try hostLayer(of: view))
        view.setFrameSize(NSSize(width: 200, height: 50))
        XCTAssertEqual(effect.effectLayer.frame.size, CGSize(width: 200, height: 50))
    }

    func testAnNSViewWithAnEffectFrees() throws {
        weak var weakView: NSView?
        weak var weakEffect: FollowingEffect?
        try autoreleasepool {
            let view = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 32))
            weakView = view
            let effect = FollowingEffect()
            weakEffect = effect
            APSKEffectHost.attach(effect, named: "following", to: try hostLayer(of: view))
        }
        drain()
        XCTAssertNil(weakView)
        XCTAssertNil(weakEffect)
    }
    #endif
}
