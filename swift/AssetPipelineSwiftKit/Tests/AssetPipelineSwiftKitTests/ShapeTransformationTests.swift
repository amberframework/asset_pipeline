// ShapeTransformationTests — the Transformations item (catalog 79): rest,
// busy, success, error and back to rest; the springs and fades equal to the
// tokens passed in; the view's frame unchanged in every state; and the
// Reduce Motion cross-fade.

import XCTest
import QuartzCore
#if canImport(AppKit)
import AppKit
#endif
@testable import AssetPipelineSwiftKit

/// The default motion tokens, as Crystal passes them.
private let tokenTiming = APSKShapeTransformation.Timing(
    morphResponse: 0.30, morphDampingFraction: 0.85,
    fadeSeconds: 0.15, restFadeSeconds: 0.24,
    standardCurve: [0.25, 0.1, 0.25, 1], outCurve: [0, 0, 0.58, 1],
    reducedMotionSeconds: 0.1, drawResponse: 0.50, drawDampingFraction: 1.0)

/// The default tokens' success and danger colors, light and dark.
private let tokenColors = APSKShapeTransformation.ResultColors(
    successLight: CGColor(srgbRed: 0.002, green: 0.428, blue: 0.237, alpha: 1),
    successDark: CGColor(srgbRed: 0.327, green: 0.743, blue: 0.477, alpha: 1),
    errorLight: CGColor(srgbRed: 0.634, green: 0.030, blue: 0.048, alpha: 1),
    errorDark: CGColor(srgbRed: 0.999, green: 0.449, blue: 0.393, alpha: 1))

private func makeTransformation(pops: Bool = true, diameter: CGFloat? = nil) -> APSKShapeTransformation {
    APSKShapeTransformation(pillDiameter: diameter, restCornerRadius: 8, popsOnSuccess: pops, timing: tokenTiming, colors: tokenColors)
}

private func plainHost() -> CALayer {
    let layer = CALayer()
    layer.bounds = CGRect(x: 0, y: 0, width: 120, height: 32)
    return layer
}

private func assertSnappy(_ animation: CAAnimation?, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
    guard let spring = animation as? CASpringAnimation else {
        return XCTFail("\(message): expected a spring", file: file, line: line)
    }
    XCTAssertEqual(Double(spring.stiffness), APSKEffectSpring.stiffness(response: 0.30), accuracy: 0.01, message, file: file, line: line)
    XCTAssertEqual(Double(spring.damping), APSKEffectSpring.damping(response: 0.30, dampingFraction: 0.85), accuracy: 0.01, message, file: file, line: line)
}

final class ShapeTransformationTests: XCTestCase {

    private var savedAppearance = APSKShapeTransformation.isDarkAppearance

    override func setUp() {
        super.setUp()
        // Full motion, whatever this Mac is set to (GitHub's Macs reduce it).
        APSKEffectEnvironment.reduceMotionOverride = false
        savedAppearance = APSKShapeTransformation.isDarkAppearance
        // The light appearance, whatever this Mac shows.
        APSKShapeTransformation.isDarkAppearance = { false }
    }

    override func tearDown() {
        APSKShapeTransformation.isDarkAppearance = savedAppearance
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    func testRestShowsTheFullShapeWithNoCap() {
        let layer = plainHost()
        let effect = makeTransformation()
        effect.attach(to: layer)
        XCTAssertTrue(layer.mask === effect.mask)
        XCTAssertEqual(effect.shape, .full)
        XCTAssertEqual(effect.glyph, .none)
        XCTAssertEqual(effect.cap.opacity, 0)
        XCTAssertEqual(effect.maskModelWidth, 120 + 2 * APSKShapeTransformation.focusRingOutset, accuracy: 0.01)
        effect.apply(state: .hover)
        effect.apply(state: .pending)
        XCTAssertEqual(effect.shape, .full, "pending waits for busy")
        XCTAssertNil(effect.mask.animation(forKey: APSKShapeTransformation.morphKey))
    }

    func testBusyClosesToACircleAsTallAsTheButtonOnTheSnappySpring() {
        let layer = plainHost()
        let effect = makeTransformation()
        effect.attach(to: layer)
        effect.apply(state: .busy)
        XCTAssertEqual(effect.shape, .pill)
        XCTAssertEqual(effect.maskModelWidth, 32, accuracy: 0.01, "the circle's diameter is the button's height")
        let box = effect.mask.path?.boundingBoxOfPath ?? .zero
        XCTAssertEqual(box.midX, 60, accuracy: 0.01, "the circle is centered")
        XCTAssertEqual(box.height, 32, accuracy: 0.01)
        assertSnappy(effect.mask.animation(forKey: APSKShapeTransformation.morphKey), "busy morph")
        XCTAssertEqual(effect.glyph, .none, "busy shows the control's own spinner, no cap")
        XCTAssertEqual(effect.cap.frame, CGRect(x: 44, y: 0, width: 32, height: 32), "the cap is the circle")
    }

    func testBusyCrossFadesTheLabelOverDurationFastOnEaseStandard() {
        let layer = plainHost()
        let content = CALayer()
        layer.addSublayer(content)
        let effect = makeTransformation()
        effect.attach(to: layer)
        effect.apply(state: .busy)
        let fade = content.animation(forKey: APSKShapeTransformation.labelFadeKey) as? CATransition
        XCTAssertEqual(fade?.type, .fade)
        XCTAssertEqual(fade?.duration ?? 0, 0.15, accuracy: 0.0001)
        XCTAssertEqual(fade?.timingFunction, CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1))
        XCTAssertNil(effect.cap.animation(forKey: kCATransition), "the cap belongs to the effect")
    }

    func testSuccessTakesTheSuccessColorDrawsTheCheckAndPops() {
        let layer = plainHost()
        let effect = makeTransformation()
        effect.attach(to: layer)
        effect.apply(state: .busy)
        effect.apply(state: .success)
        XCTAssertEqual(effect.glyph, .check)
        XCTAssertEqual(effect.cap.opacity, 1)
        XCTAssertEqual(effect.cap.fillColor, tokenColors.successLight)
        let fade = effect.cap.animation(forKey: APSKShapeTransformation.capFadeKey) as? CABasicAnimation
        XCTAssertEqual(fade?.duration ?? 0, 0.15, accuracy: 0.0001, "the color lands within the 240 ms window")
        XCTAssertEqual(fade?.timingFunction, CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1))
        let pop = effect.cap.animation(forKey: APSKShapeTransformation.popKey) as? CASpringAnimation
        assertSnappy(pop, "success pop")
        XCTAssertEqual(pop?.fromValue as? CGFloat, 0.92)
        XCTAssertEqual(pop?.toValue as? CGFloat, 1)
        XCTAssertEqual(pop?.keyPath, "transform.scale")
        let draw = effect.glyphLayer.animation(forKey: APSKShapeTransformation.drawKey) as? CASpringAnimation
        XCTAssertEqual(Double(draw?.stiffness ?? 0), APSKEffectSpring.stiffness(response: 0.50), accuracy: 0.01, "the check draws in on spring-smooth")
        XCTAssertEqual(Double(draw?.damping ?? 0), APSKEffectSpring.damping(response: 0.50, dampingFraction: 1.0), accuracy: 0.01)
        XCTAssertEqual(effect.glyphLayer.animation(forKey: APSKShapeTransformation.drawKey).flatMap { ($0 as? CABasicAnimation)?.keyPath }, "strokeEnd")
        XCTAssertEqual(effect.shape, .pill)
    }

    func testSuccessWithoutBusyStillClosesTheShape() {
        let layer = plainHost()
        let effect = makeTransformation()
        effect.attach(to: layer)
        effect.apply(state: .pending)
        effect.apply(state: .success)
        XCTAssertEqual(effect.shape, .pill, "a quick action skips busy and still lands in the circle")
        XCTAssertEqual(effect.glyph, .check)
    }

    func testDarkAppearanceTakesTheDarkTokenColors() {
        APSKShapeTransformation.isDarkAppearance = { true }
        let layer = plainHost()
        let effect = makeTransformation()
        effect.attach(to: layer)
        effect.apply(state: .busy)
        effect.apply(state: .success)
        XCTAssertEqual(effect.cap.fillColor, tokenColors.successDark)
        effect.apply(state: .pressed)
        effect.apply(state: .busy)
        effect.apply(state: .error)
        XCTAssertEqual(effect.cap.fillColor, tokenColors.errorDark)
    }

    func testPopCanBeTurnedOff() {
        let layer = plainHost()
        let effect = makeTransformation(pops: false)
        effect.attach(to: layer)
        effect.apply(state: .busy)
        effect.apply(state: .success)
        XCTAssertNil(effect.cap.animation(forKey: APSKShapeTransformation.popKey))
        XCTAssertNotNil(effect.glyphLayer.animation(forKey: APSKShapeTransformation.drawKey))
    }

    func testErrorTakesTheErrorColorAndGlyphWithNoPop() {
        let layer = plainHost()
        let effect = makeTransformation()
        effect.attach(to: layer)
        effect.apply(state: .busy)
        effect.apply(state: .error)
        XCTAssertEqual(effect.glyph, .error)
        XCTAssertEqual(effect.cap.fillColor, tokenColors.errorLight)
        XCTAssertEqual(effect.cap.opacity, 1)
        XCTAssertNil(effect.cap.animation(forKey: APSKShapeTransformation.popKey))
        XCTAssertEqual(effect.shape, .pill)
    }

    func testRestOpensTheShapeAndFadesTheLabelBackOverDurationBase() {
        for outcome in [APSKEffectState.success, .error] {
            let layer = plainHost()
            let content = CALayer()
            layer.addSublayer(content)
            let effect = makeTransformation()
            effect.attach(to: layer)
            effect.apply(state: .busy)
            effect.apply(state: outcome)
            // Success rests after hold-success; error rests on the next press.
            effect.apply(state: outcome == .success ? .rest : .pressed)
            XCTAssertEqual(effect.shape, .full, "\(outcome) back to rest")
            XCTAssertEqual(effect.glyph, .none)
            XCTAssertEqual(effect.cap.opacity, 0)
            XCTAssertEqual(effect.maskModelWidth, 126, accuracy: 0.01)
            let openMorph = effect.mask.animation(forKey: APSKShapeTransformation.morphKey)
            if outcome == .success {
                assertSnappy(openMorph, "open morph after success")
            } else {
                // Error to rest: ease-standard over duration-fast, the shape too.
                XCTAssertFalse(openMorph is CASpringAnimation)
                XCTAssertEqual(openMorph?.duration ?? 0, 0.15, accuracy: 0.0001)
                XCTAssertEqual(openMorph?.timingFunction, CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1))
            }
            let label = content.animation(forKey: APSKShapeTransformation.labelFadeKey) as? CATransition
            // Success rests over duration-base; error over duration-fast,
            // inside the timing table's 200 ms error-to-rest maximum.
            let expected = outcome == .success ? 0.24 : 0.15
            XCTAssertEqual(label?.duration ?? 0, expected, accuracy: 0.0001, "\(outcome)")
            XCTAssertEqual(label?.timingFunction, CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1))
            let capFade = effect.cap.animation(forKey: APSKShapeTransformation.capFadeKey) as? CABasicAnimation
            XCTAssertEqual(capFade?.duration ?? 0, expected, accuracy: 0.0001)
            XCTAssertLessThanOrEqual(expected, outcome == .error ? 0.2 : 0.3)
        }
    }

    func testTheHostKeepsItsBoundsInEveryState() {
        let layer = plainHost()
        let before = layer.bounds
        let effect = makeTransformation()
        effect.attach(to: layer)
        for state in [APSKEffectState.pending, .busy, .success, .rest, .pending, .busy, .error, .pressed, .rest] {
            effect.apply(state: state)
            XCTAssertEqual(layer.bounds, before, "\(state)")
            XCTAssertEqual(effect.mask.frame, before)
        }
    }

    func testReduceMotionCrossFadesWithNoSpringAndNoPop() {
        APSKEffectEnvironment.reduceMotionOverride = true
        let layer = plainHost()
        let content = CALayer()
        layer.addSublayer(content)
        let effect = makeTransformation()
        effect.attach(to: layer)
        effect.apply(state: .busy)
        XCTAssertEqual(effect.shape, .pill)
        XCTAssertNil(effect.mask.animation(forKey: APSKShapeTransformation.morphKey), "no spring")
        let fade = effect.mask.animation(forKey: kCATransition) as? CATransition
        XCTAssertEqual(fade?.duration ?? 0, 0.1, accuracy: 0.0001, "the shape change is the 100 ms cross-fade")
        XCTAssertEqual((content.animation(forKey: APSKShapeTransformation.labelFadeKey) as? CATransition)?.duration ?? 0, 0.1, accuracy: 0.0001)
        effect.apply(state: .success)
        XCTAssertNil(effect.cap.animation(forKey: APSKShapeTransformation.popKey), "no pop")
        XCTAssertNil(effect.glyphLayer.animation(forKey: APSKShapeTransformation.drawKey))
        XCTAssertEqual((effect.cap.animation(forKey: APSKShapeTransformation.capFadeKey) as? CABasicAnimation)?.duration ?? 0, 0.1, accuracy: 0.0001)
        effect.apply(state: .rest)
        XCTAssertEqual(effect.shape, .full)
        XCTAssertNil(effect.mask.animation(forKey: APSKShapeTransformation.morphKey))
    }

    func testDetachPutsTheMaskBack() {
        let layer = plainHost()
        let effect = makeTransformation()
        effect.attach(to: layer)
        effect.apply(state: .busy)
        effect.detach()
        XCTAssertNil(layer.mask)
        XCTAssertNil(effect.cap.superlayer)
        XCTAssertEqual(effect.shape, .full)
    }

    func testAnExplicitDiameterIsCenteredAndCappedAtTheWidth() {
        let pill = APSKShapeTransformation.pillRect(in: CGRect(x: 0, y: 0, width: 120, height: 32), diameter: 28)
        XCTAssertEqual(pill, CGRect(x: 46, y: 2, width: 28, height: 28))
        let narrow = APSKShapeTransformation.pillRect(in: CGRect(x: 0, y: 0, width: 20, height: 32), diameter: nil)
        XCTAssertEqual(narrow.width, 20)
    }

    func testEntryPointsAttachAndReadBack() {
        let layer = plainHost()
        let pointer = Unmanaged.passUnretained(layer).toOpaque()
        XCTAssertEqual(apskEffectShapeTransformationShape(pointer), -1)
        apskEffectShapeTransformationAttach(pointer, 0, 8, 1, 0.30, 0.85, 0.15, 0.24,
                                            0.25, 0.1, 0.25, 1, 0, 0, 0.58, 1, 0.1,
                                            0.50, 1.0, [0, 0.4, 0.2, 1], [0.3, 0.7, 0.5, 1], [0.6, 0, 0, 1], [1, 0.4, 0.4, 1])
        XCTAssertEqual(apskEffectShapeTransformationShape(pointer), 0)
        XCTAssertEqual(apskEffectShapeTransformationTiming(pointer, 0), 0.30)
        XCTAssertEqual(apskEffectShapeTransformationTiming(pointer, 1), 0.85)
        XCTAssertEqual(apskEffectShapeTransformationTiming(pointer, 2), 0.15)
        XCTAssertEqual(apskEffectShapeTransformationTiming(pointer, 3), 0.24)
        XCTAssertEqual(apskEffectShapeTransformationTiming(pointer, 4), 0.1)
        XCTAssertEqual(apskEffectShapeTransformationTiming(pointer, 5), 0.50)
        XCTAssertEqual(apskEffectShapeTransformationTiming(pointer, 6), 1.0)
        XCTAssertEqual(apskEffectShapeTransformationTiming(pointer, 9), -1)
        APSKEffectHost.apply(state: .busy, to: layer)
        XCTAssertEqual(apskEffectShapeTransformationShape(pointer), 1)
        XCTAssertEqual(apskEffectShapeTransformationMaskWidth(pointer), 32, accuracy: 0.01)
        APSKEffectHost.apply(state: .success, to: layer)
        XCTAssertEqual(apskEffectShapeTransformationGlyph(pointer), 1)
        APSKEffectHost.detachAll(from: layer)
        XCTAssertEqual(apskEffectShapeTransformationMaskWidth(pointer), -1)
    }

    #if os(macOS)
    func testAppKitButtonKeepsItsFrameInEveryPhaseAndTheSpinnerSitsInTheCircle() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save changes", overrides: ButtonOverrides(), actionToken: 0)
        state.actionPhase.runsActions = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        view.wantsLayer = true
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        guard let layer = view.layer else { return XCTFail("the view has a layer") }
        let effect = makeTransformation()
        effect.attach(to: layer)
        view.layoutSubtreeIfNeeded()
        XCTAssertTrue(effect.drawsSurface, "the AppKit button hands its surface over")
        XCTAssertEqual(effect.fill.frame, view.button.frame)
        let frame = view.frame
        let buttonFrame = view.button.frame
        for each in [APSKEffectState.busy, .success, .rest, .busy, .error, .pressed] {
            effect.apply(state: each)
            view.layoutSubtreeIfNeeded()
            XCTAssertEqual(view.frame, frame, "the view's frame holds in \(each)")
            XCTAssertEqual(view.button.frame, buttonFrame)
        }
        effect.apply(state: .busy)
        let circle = APSKShapeTransformation.pillRect(in: view.button.frame, diameter: nil)
        let spinner = view.look.spinner.frame
        let spinnerInView = view.button.convert(spinner, to: view)
        XCTAssertTrue(circle.insetBy(dx: -0.5, dy: -0.5).contains(spinnerInView), "spinner \(spinnerInView) inside \(circle)")
        effect.detach()
        XCTAssertTrue(view.button.isBordered)
    }
    #endif
}

#if os(macOS)
/// The pixels of *layer* as `render(in:)` draws them (what the tap-latency
/// lane reads), at one pixel per point over a white background.
private func renderedPixels(_ layer: CALayer) -> (width: Int, height: Int, bytes: [UInt8]) {
    let width = Int(layer.bounds.width), height = Int(layer.bounds.height)
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        layer.render(in: context)
    }
    return (width, height, bytes)
}

private func luma(_ pixels: (width: Int, height: Int, bytes: [UInt8]), x: Int, y: Int) -> Double {
    let i = (y * pixels.width + x) * 4
    return 0.299 * Double(pixels.bytes[i]) + 0.587 * Double(pixels.bytes[i + 1]) + 0.114 * Double(pixels.bytes[i + 2])
}

/// How many pixels differ from the white background.
private func coverage(_ pixels: (width: Int, height: Int, bytes: [UInt8])) -> Int {
    var covered = 0
    for y in 0..<pixels.height { for x in 0..<pixels.width where luma(pixels, x: x, y: y) < 243 { covered += 1 } }
    return covered
}

final class ShapeTransformationRenderedLookTests: XCTestCase {
    private var savedAppearance = APSKShapeTransformation.isDarkAppearance
    private var savedAccent = APSKShapeTransformation.accentColor

    override func setUp() {
        super.setUp()
        // Full motion, whatever this Mac is set to (GitHub's Macs reduce it).
        APSKEffectEnvironment.reduceMotionOverride = false
        savedAppearance = APSKShapeTransformation.isDarkAppearance
        savedAccent = APSKShapeTransformation.accentColor
        APSKShapeTransformation.isDarkAppearance = { false }
        APSKShapeTransformation.accentColor = { CGColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1) }
    }

    override func tearDown() {
        APSKShapeTransformation.isDarkAppearance = savedAppearance
        APSKShapeTransformation.accentColor = savedAccent
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    /// An AppKit button with the transformation attached, laid out at its size.
    private func mountedButton() -> (APSKAppKitButtonView, APSKShapeTransformation, CALayer) {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Tap me (slow)", overrides: ButtonOverrides(), actionToken: 0)
        state.actionPhase.runsActions = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        view.wantsLayer = true
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        let effect = makeTransformation()
        effect.attach(to: view.layer!)
        view.layoutSubtreeIfNeeded()
        return (view, effect, view.layer!)
    }

    func testThePressedLookDarkensTheFillInTheFrameOfThePress() {
        let (view, effect, layer) = mountedButton()
        let rest = renderedPixels(layer)
        effect.apply(state: .pressed)
        XCTAssertTrue(effect.isPressed)
        XCTAssertNil(effect.fill.animation(forKey: APSKShapeTransformation.pressFadeKey), "no motion: the darker fill is the model at once")
        let pressed = renderedPixels(layer)
        // A point on the fill clear of the title: its left end, mid-height.
        let x = 3, y = rest.height / 2
        XCTAssertLessThan(luma(pressed, x: x, y: y), luma(rest, x: x, y: y) - 5, "the held fill is darker")
        effect.apply(state: .pending)
        XCTAssertFalse(effect.isPressed)
        let fade = effect.fill.animation(forKey: APSKShapeTransformation.pressFadeKey) as? CABasicAnimation
        XCTAssertEqual(fade?.duration ?? 0, 0.15, accuracy: 0.0001, "the release fades back over duration-fast")
        XCTAssertEqual(fade?.timingFunction, CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1))
        effect.detach()
        _ = view
    }

    func testTheBusyLookDrawsOnlyTheCircleAndTheRenderedTreeShowsIt() {
        let (view, effect, layer) = mountedButton()
        let rest = renderedPixels(layer)
        effect.apply(state: .busy)
        view.layoutSubtreeIfNeeded()
        let busy = renderedPixels(layer)
        // The mask is drawn by render(in:): only the circle centered on the
        // bezel is left. A button that runs actions keeps room for its error
        // line below the bezel (#100), so the view is taller than the bezel:
        // probe rows of the bezel, not of the whole view. The bitmap's first
        // row is the view's bottom, so the bezel's view row y is bitmap row
        // height - 1 - y.
        let bezel = view.effectSurfaceFrame
        XCTAssertGreaterThan(busy.height, Int(bezel.height), "the view keeps room for the error line below the bezel")
        let bezelMiddleRow = busy.height - 1 - Int(bezel.midY)
        let nearBezelEdgeRow = busy.height - Int(bezel.maxY) + 2
        XCTAssertEqual(luma(busy, x: 1, y: bezelMiddleRow), 255, accuracy: 1, "outside the circle shows the background")
        XCTAssertLessThan(luma(busy, x: busy.width / 2, y: nearBezelEdgeRow), 250, "the circle's edge is drawn")
        let restCovered = coverage(rest), busyCovered = coverage(busy)
        XCTAssertLessThan(Double(busyCovered), Double(restCovered) * 0.6, "busy covers \(busyCovered) of \(restCovered) rest pixels")
        effect.detach()
    }
}
#endif
