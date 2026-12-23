// ControlShapeEffectsTests — the press squeeze (survey row 56) and the lit
// button (row 36): where the squeeze scales around, the two curves of a
// press, the first-frame pressed look, Reduce Motion, and the surface the
// AppKit button hands over.

import XCTest
import QuartzCore
#if canImport(AppKit)
import AppKit
#endif
@testable import AssetPipelineSwiftKit

private let interactive = APSKPressSqueeze.Spring(response: 0.15, dampingFraction: 0.86)
private let snappy = APSKPressSqueeze.Spring(response: 0.30, dampingFraction: 0.85)

private func makeSqueeze(scale: CGFloat = 0.97) -> APSKPressSqueeze {
    APSKPressSqueeze(scale: scale, pressIn: interactive, release: snappy, reducedMotionSeconds: 0.1)
}

private func litTiming() -> APSKLitButton.Timing {
    APSKLitButton.Timing(pressInResponse: 0.15, pressInDampingFraction: 0.86, releaseResponse: 0.30,
                         releaseDampingFraction: 0.85, releaseFadeSeconds: 0.15,
                         releaseFadeCurve: CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1),
                         reducedMotionSeconds: 0.1)
}

/// The point `transform` sends `point` to when Core Animation applies it
/// around `anchor` (in the same coordinates).
private func apply(_ transform: CATransform3D, to point: CGPoint, around anchor: CGPoint) -> CGPoint {
    let affine = CATransform3DGetAffineTransform(transform)
    let moved = CGPoint(x: point.x - anchor.x, y: point.y - anchor.y).applying(affine)
    return CGPoint(x: moved.x + anchor.x, y: moved.y + anchor.y)
}

final class ControlShapeEffectsTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // Motion cases must not depend on the runner's accessibility settings.
        APSKEffectEnvironment.reduceMotionOverride = false
    }

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    // MARK: - Press squeeze

    func testSqueezeScalesAroundTheCenterForAnyAnchor() {
        for anchor in [CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 0.25)] {
            let layer = CALayer()
            layer.bounds = CGRect(x: 0, y: 0, width: 120, height: 40)
            layer.anchorPoint = anchor
            let transform = APSKPressSqueeze.squeezeTransform(scale: 0.9, in: layer)
            let anchorPoint = CGPoint(x: 120 * anchor.x, y: 40 * anchor.y)
            let center = apply(transform, to: CGPoint(x: 60, y: 20), around: anchorPoint)
            XCTAssertEqual(center.x, 60, accuracy: 0.001)
            XCTAssertEqual(center.y, 20, accuracy: 0.001)
            let corner = apply(transform, to: .zero, around: anchorPoint)
            XCTAssertEqual(corner.x, 6, accuracy: 0.001, "the left edge moves in by 5 % of the width")
            XCTAssertEqual(corner.y, 2, accuracy: 0.001)
        }
    }

    func testPressStartsInItsOwnTransactionOnTheInteractiveSpring() {
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 30)
        let squeeze = makeSqueeze()
        squeeze.attach(to: layer)
        squeeze.apply(state: .pressed)
        XCTAssertEqual(squeeze.currentScale, 0.97)
        XCTAssertEqual(layer.sublayerTransform.m11, 0.97, accuracy: 0.0001, "the model is at the end value at once")
        let animation = layer.animation(forKey: APSKPressSqueeze.animationKey) as? CASpringAnimation
        XCTAssertNotNil(animation, "the press-in is a spring added in the press's own transaction")
        XCTAssertEqual(Double(animation?.stiffness ?? 0), APSKEffectSpring.stiffness(response: 0.15), accuracy: 0.01)
        XCTAssertEqual(Double(animation?.damping ?? 0), APSKEffectSpring.damping(response: 0.15, dampingFraction: 0.86), accuracy: 0.01)
    }

    func testReleaseSpringsBackOnTheSnappySpring() {
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 30)
        let squeeze = makeSqueeze()
        squeeze.attach(to: layer)
        squeeze.apply(state: .pressed)
        squeeze.apply(state: .pending)
        XCTAssertEqual(squeeze.currentScale, 1)
        XCTAssertTrue(CATransform3DIsIdentity(layer.sublayerTransform))
        let animation = layer.animation(forKey: APSKPressSqueeze.animationKey) as? CASpringAnimation
        XCTAssertEqual(Double(animation?.stiffness ?? 0), APSKEffectSpring.stiffness(response: 0.30), accuracy: 0.01)
        XCTAssertEqual(Double(animation?.damping ?? 0), APSKEffectSpring.damping(response: 0.30, dampingFraction: 0.85), accuracy: 0.01)
    }

    func testStatesOtherThanPressedLeaveARestingControlAlone() {
        let layer = CALayer()
        let squeeze = makeSqueeze()
        squeeze.attach(to: layer)
        for state in [APSKEffectState.hover, .focus, .busy, .success, .error, .disabled] {
            squeeze.apply(state: state)
            XCTAssertNil(layer.animation(forKey: APSKPressSqueeze.animationKey), "\(state) starts no motion")
        }
    }

    func testReduceMotionDimsInsteadOfShrinking() {
        APSKEffectEnvironment.reduceMotionOverride = true
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 30)
        let squeeze = makeSqueeze()
        squeeze.attach(to: layer)
        squeeze.apply(state: .pressed)
        XCTAssertTrue(CATransform3DIsIdentity(layer.sublayerTransform), "no scale under Reduce Motion")
        XCTAssertEqual(layer.opacity, 0.85, accuracy: 0.001)
        let fade = layer.animation(forKey: APSKPressSqueeze.animationKey) as? CABasicAnimation
        XCTAssertFalse(fade is CASpringAnimation)
        XCTAssertEqual(fade?.duration ?? 0, 0.1, accuracy: 0.0001)
        squeeze.apply(state: .rest)
        XCTAssertEqual(layer.opacity, 1, accuracy: 0.001)
    }

    func testDetachPutsTheContentBack() {
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 30)
        let squeeze = makeSqueeze()
        squeeze.attach(to: layer)
        squeeze.apply(state: .pressed)
        squeeze.detach()
        XCTAssertTrue(CATransform3DIsIdentity(layer.sublayerTransform))
        XCTAssertNil(layer.animation(forKey: APSKPressSqueeze.animationKey))
    }

    func testSqueezeEntryPointAttachesUnderItsName() {
        let layer = CALayer()
        let pointer = Unmanaged.passUnretained(layer).toOpaque()
        apskEffectPressSqueezeAttach(pointer, 0.94, 0.15, 0.86, 0.30, 0.85, 0.1)
        XCTAssertEqual(apskEffectPressSqueezeScale(pointer), 1)
        APSKEffectHost.apply(state: .pressed, to: layer)
        XCTAssertEqual(apskEffectPressSqueezeScale(pointer), 0.94, accuracy: 0.0001)
        APSKEffectHost.detachAll(from: layer)
        XCTAssertEqual(apskEffectPressSqueezeScale(pointer), -1)
    }

    // MARK: - Lit button

    func testLitButtonOnAPlainLayerAddsTheOuterLightOnly() {
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 120, height: 32)
        let lit = APSKLitButton(color: CGColor(srgbRed: 0.36, green: 0.36, blue: 0.94, alpha: 1), cornerRadius: 10, timing: litTiming())
        lit.attach(to: layer)
        XCTAssertFalse(lit.drawsSurface)
        XCTAssertNil(lit.fill.superlayer, "no fill over a control that keeps its own")
        XCTAssertTrue(layer.sublayers?.first === lit.surface, "the light sits under the control's content")
        XCTAssertNotNil(lit.glow.shadowPath)
        XCTAssertEqual(lit.glow.shadowRadius, 12)
        lit.detach()
        XCTAssertNil(lit.surface.superlayer)
    }

    func testPressedLookLandsWithNoMotionAndTheSinkSprings() {
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 120, height: 32)
        let lit = APSKLitButton(color: nil, cornerRadius: 10, timing: litTiming())
        lit.attach(to: layer)
        lit.apply(state: .pressed)
        XCTAssertTrue(lit.isPressed)
        XCTAssertEqual(lit.glow.opacity, 0)
        XCTAssertEqual(lit.contact.opacity, 0)
        XCTAssertNil(lit.glow.animationKeys(), "the pressed light is not animated: it is on screen in the first frame")
        let sink = lit.surface.animation(forKey: APSKLitButton.sinkKey) as? CASpringAnimation
        XCTAssertNotNil(sink)
        XCTAssertEqual(Double(sink?.stiffness ?? 0), APSKEffectSpring.stiffness(response: 0.15), accuracy: 0.01)
        XCTAssertEqual(abs(lit.surface.transform.m42), 1, accuracy: 0.0001, "the surface sinks 1 point")

        lit.apply(state: .rest)
        XCTAssertFalse(lit.isPressed)
        XCTAssertEqual(lit.glow.opacity, 1)
        let fade = lit.glow.animation(forKey: APSKLitButton.fadeKey) as? CABasicAnimation
        XCTAssertEqual(fade?.duration ?? 0, 0.15, accuracy: 0.0001, "the light fades back over duration-fast")
        let back = lit.surface.animation(forKey: APSKLitButton.sinkKey) as? CASpringAnimation
        XCTAssertEqual(Double(back?.stiffness ?? 0), APSKEffectSpring.stiffness(response: 0.30), accuracy: 0.01)
        XCTAssertTrue(CATransform3DIsIdentity(lit.surface.transform))
    }

    func testReduceMotionKeepsTheLightFlipAndDropsTheSink() {
        APSKEffectEnvironment.reduceMotionOverride = true
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 120, height: 32)
        let lit = APSKLitButton(color: nil, cornerRadius: 10, timing: litTiming())
        lit.attach(to: layer)
        lit.apply(state: .pressed)
        XCTAssertEqual(lit.glow.opacity, 0)
        XCTAssertNil(lit.surface.animation(forKey: APSKLitButton.sinkKey))
        XCTAssertTrue(CATransform3DIsIdentity(lit.surface.transform))
        lit.apply(state: .rest)
        let fade = lit.glow.animation(forKey: APSKLitButton.fadeKey) as? CABasicAnimation
        XCTAssertEqual(fade?.duration ?? 0, 0.1, accuracy: 0.0001)
    }

    func testPressedGradientIsTheRestGradientSwapped() {
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 120, height: 32)
        let base = CGColor(srgbRed: 0.36, green: 0.36, blue: 0.94, alpha: 1)
        let lit = APSKLitButton(color: base, cornerRadius: 10, timing: litTiming())
        lit.attach(to: layer)
        let rest = lit.fill.colors as? [CGColor] ?? []
        XCTAssertEqual(rest.count, 2)
        XCTAssertEqual(rest.last, base, "the bottom of the fill is the button's color")
        lit.apply(state: .pressed)
        XCTAssertEqual(lit.fill.colors as? [CGColor] ?? [], Array(rest.reversed()))
        lit.apply(state: .rest)
        XCTAssertEqual(lit.fill.colors as? [CGColor] ?? [], rest)
        lit.detach()
    }

    func testLighterTintMixesTowardWhite() {
        let lighter = APSKLitButton.lighter(CGColor(srgbRed: 0, green: 0.5, blue: 1, alpha: 1), by: 0.5)
        let components = lighter.components ?? []
        XCTAssertEqual(components[0], 0.5, accuracy: 0.001)
        XCTAssertEqual(components[1], 0.75, accuracy: 0.001)
        XCTAssertEqual(components[2], 1, accuracy: 0.001)
    }

    #if os(macOS)
    func testAppKitButtonHandsOverItsSurfaceAndKeepsItsSize() {
        let (view, _) = APSKAppKitButtonFactory.make(label: "Get started", overrides: ButtonOverrides(), actionToken: 0)
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.wantsLayer = true
        view.layoutSubtreeIfNeeded()
        let sizeBefore = view.intrinsicContentSize
        guard let layer = view.layer else { return XCTFail("the view has a layer") }
        let lit = APSKLitButton(color: nil, cornerRadius: 10, timing: litTiming())
        lit.attach(to: layer)
        XCTAssertTrue(lit.drawsSurface)
        XCTAssertFalse(view.button.isBordered, "the effect draws the fill; the button draws only its title")
        XCTAssertEqual(view.intrinsicContentSize, sizeBefore, "the button keeps its push-button size")
        XCTAssertEqual(view.button.attributedTitle.string, "Get started")
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(lit.fill.frame, view.button.frame)
        XCTAssertTrue(layer.sublayers?.first === lit.surface)
        lit.detach()
        XCTAssertTrue(view.button.isBordered)
        XCTAssertEqual(view.button.title, "Get started")
    }

    func testFlippedHostLightsTheTopEdge() {
        let (view, _) = APSKAppKitButtonFactory.make(label: "Go", overrides: ButtonOverrides(), actionToken: 0)
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.wantsLayer = true
        view.layoutSubtreeIfNeeded()
        guard let layer = view.layer else { return XCTFail("the view has a layer") }
        let lit = APSKLitButton(color: nil, cornerRadius: 10, timing: litTiming())
        lit.attach(to: layer)
        view.layoutSubtreeIfNeeded()
        let yDown = APSKEffectGeometry.isYDown(in: layer)
        XCTAssertEqual(yDown, layer.isGeometryFlipped != (layer.superlayer?.isGeometryFlipped ?? false))
        // The highlight sits on the edge that is the top on screen.
        let top = yDown ? 0 : lit.fill.bounds.height - 1
        XCTAssertEqual(lit.highlight.frame.minY, top, accuracy: 0.001)
        XCTAssertGreaterThan(lit.glow.shadowOffset.height * (yDown ? 1 : -1), 0, "the glow falls downward on screen")
        lit.detach()
    }
    /// Attaches the lit button first, then sizes the view the way a stack
    /// does after mounting, and returns the fill and the bezel frames.
    private func litFillAfterLateFrame(withActionParts: Bool) -> (fill: CGRect, button: CGRect) {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Get started", overrides: ButtonOverrides(), actionToken: 0)
        if withActionParts {
            state.actionPhase.runsActions = true
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        view.wantsLayer = true
        let lit = APSKLitButton(color: nil, cornerRadius: 10, timing: litTiming())
        lit.attach(to: view.layer!)
        let size = view.intrinsicContentSize
        view.frame = NSRect(x: 0, y: 0, width: size.width + 40, height: size.height)
        view.layoutSubtreeIfNeeded()
        let frames = (fill: lit.fill.frame, button: view.button.frame)
        lit.detach()
        return frames
    }

    func testFillFollowsAButtonWithNoActionWhenItsFrameArrivesAfterAttach() {
        let frames = litFillAfterLateFrame(withActionParts: false)
        XCTAssertNotEqual(frames.button.width, 0)
        XCTAssertEqual(frames.fill, frames.button, "no-action button: fill \(frames.fill) vs button \(frames.button)")
    }

    func testFillFollowsAButtonWithActionPartsWhenItsFrameArrivesAfterAttach() {
        let frames = litFillAfterLateFrame(withActionParts: true)
        XCTAssertEqual(frames.fill, frames.button, "action button: fill \(frames.fill) vs button \(frames.button)")
    }
    #endif
}
