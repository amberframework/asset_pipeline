// ValueMotionTests — wave C3: the stroke drawer (the drawn check mark and the
// icon draw-in), the digit roll (the stepper's value and the rolling
// number), the AppKit checkbox and the AppKit stepper. Each motion is read
// from the animations it puts on its layers: their kind, key path, length
// and end values, against the motion tokens.

import XCTest
import QuartzCore
@testable import AssetPipelineSwiftKit
#if os(macOS)
import AppKit
#endif

final class ValueMotionTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // The rolls waiting for the commit are one queue for the app: each
        // test starts with none left from another.
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertFalse(APSKDigitRollEffect.hasPendingRolls)
    }

    override func tearDown() {
        APSKDigitRollEffect.startPendingRolls()
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    // MARK: - Spring curve

    func testTheSampledSpringCurveIsTheWebsLinearToken() {
        // DESIGN_GUIDE_SPEC 4.3, `--ap-motion-spring-smooth` and
        // `--ap-motion-spring-snappy`.
        let smooth: [Double] = [0, 0.079, 0.236, 0.403, 0.551, 0.671, 0.764, 0.833, 0.883, 0.919, 0.945,
                                0.962, 0.974, 0.983, 0.988, 0.992, 0.995, 0.997, 0.998, 0.998, 1]
        let snappy: [Double] = [0, 0.075, 0.234, 0.411, 0.574, 0.708, 0.811, 0.885, 0.935, 0.968, 0.987,
                                0.999, 1.004, 1.006, 1.006, 1.005, 1.004, 1.003, 1.002, 1.002, 1]
        for (spring, expected) in [(AssetPipelineMotion.springSmooth, smooth), (AssetPipelineMotion.springSnappy, snappy)] {
            let samples = APSKEffectSpring.sampledCurve(spring)
            XCTAssertEqual(samples.count, expected.count)
            for (sample, point) in zip(samples, expected) {
                XCTAssertEqual(sample, point, accuracy: 0.0015)
            }
        }
    }

    func testAMotionSpringFromCrystalMatchesTheToken() {
        let spring = APSKEffectSpring.motionSpring(response: 0.3, dampingFraction: 0.85)
        XCTAssertEqual(spring.stiffness, AssetPipelineMotion.springSnappy.stiffness, accuracy: 0.001)
        XCTAssertEqual(spring.damping, AssetPipelineMotion.springSnappy.damping, accuracy: 0.001)
    }

    // MARK: - Stroke draw

    func testTheCheckMarkDrawsInWithinTheSuccessWindow() throws {
        let layer = CAShapeLayer()
        layer.strokeEnd = 0
        APSKStrokeDraw.draw([layer], to: 1, timing: .checkMarkDrawIn, reduceMotion: false)
        XCTAssertEqual(layer.strokeEnd, 1)
        let draw = try XCTUnwrap(layer.animation(forKey: APSKStrokeDraw.animationKey) as? CAKeyframeAnimation)
        XCTAssertEqual(draw.keyPath, "strokeEnd")
        XCTAssertEqual(draw.duration, AssetPipelineMotion.durationBase, accuracy: 0.0001)
        let values = try XCTUnwrap(draw.values as? [CGFloat])
        XCTAssertEqual(values.first ?? -1, 0, accuracy: 0.0001)
        XCTAssertEqual(values.last ?? -1, 1, accuracy: 0.0001)
        XCTAssertEqual(values.count, 21)
    }

    func testTheCheckMarkUndrawsOverTheRevertWindow() throws {
        let layer = CAShapeLayer()
        layer.strokeEnd = 1
        APSKStrokeDraw.draw([layer], to: 0, timing: .checkMarkUndraw, reduceMotion: false)
        XCTAssertEqual(layer.strokeEnd, 0)
        let undraw = try XCTUnwrap(layer.animation(forKey: APSKStrokeDraw.animationKey))
        // At least 300 ms, so the person sees the value go back (spec 2.4).
        XCTAssertGreaterThanOrEqual(undraw.duration, 0.3)
        XCTAssertEqual(undraw.duration, AssetPipelineMotion.durationSlow, accuracy: 0.0001)
        // Still visibly moving at 300 ms: less than 90 % of the way (the
        // spec's "done" rule).
        let at300 = APSKStrokeDrawTiming.checkMarkUndraw.progress(at: 0.3)
        XCTAssertLessThan(at300, 0.9)
        // The squeezed spring this replaced fails the same check.
        let squeezed = APSKStrokeDrawTiming.springCurve(AssetPipelineMotion.springSmooth, within: AssetPipelineMotion.durationSlow)
        XCTAssertGreaterThan(squeezed.progress(at: 0.3), 0.9)
    }

    func testReduceMotionCrossFadesTheStrokeInsteadOfDrawingIt() {
        let layer = CAShapeLayer()
        layer.strokeEnd = 0
        APSKStrokeDraw.draw([layer], to: 1, timing: .checkMarkDrawIn, reduceMotion: true)
        XCTAssertEqual(layer.strokeEnd, 1)
        XCTAssertNil(layer.animation(forKey: APSKStrokeDraw.animationKey))
        let fade = layer.animation(forKey: kCATransition) as? CATransition
        XCTAssertEqual(fade?.type, .fade)
        XCTAssertEqual(fade?.duration ?? 0, APSKEffectEnvironment.reducedMotionCrossFadeDuration, accuracy: 0.0001)
    }

    func testASpringDrawPlaysTheSpringItself() throws {
        let animation = APSKStrokeDraw.animation(from: 0, to: 1, timing: .spring(AssetPipelineMotion.springSmooth))
        let spring = try XCTUnwrap(animation as? CASpringAnimation)
        XCTAssertEqual(Double(spring.stiffness), AssetPipelineMotion.springSmooth.stiffness, accuracy: 0.001)
        XCTAssertEqual(Double(spring.damping), AssetPipelineMotion.springSmooth.damping, accuracy: 0.001)
        XCTAssertEqual(spring.mass, 1)
    }

    // MARK: - Icon draw-in on a spring (F3 review N4)

    func testAnIconDrawsInOnASpringToken() throws {
        let icon = APSKIconLayer(iconName: .check)
        icon.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        icon.layoutIfNeeded()
        icon.drawIn(spring: AssetPipelineMotion.springSmooth, reduceMotion: false)
        let strokes = (icon.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
            .filter { $0.animation(forKey: "apsk.icon.drawIn") != nil }
        XCTAssertFalse(strokes.isEmpty)
        for stroke in strokes {
            let spring = try XCTUnwrap(stroke.animation(forKey: "apsk.icon.drawIn") as? CASpringAnimation)
            XCTAssertEqual(spring.keyPath, "strokeEnd")
            XCTAssertEqual(Double(spring.stiffness), AssetPipelineMotion.springSmooth.stiffness, accuracy: 0.001)
            // Matches the web's 735 ms draw-in to within a frame.
            XCTAssertEqual(spring.duration, AssetPipelineMotion.springSmooth.settleDuration, accuracy: 0.0167)
        }
    }

    func testAnIconsSpringDrawInUnderReduceMotionIsAFade() throws {
        let icon = APSKIconLayer(iconName: .check)
        icon.drawIn(spring: AssetPipelineMotion.springSmooth, reduceMotion: true)
        let fade = try XCTUnwrap(icon.animation(forKey: "apsk.icon.drawIn") as? CABasicAnimation)
        XCTAssertEqual(fade.keyPath, "opacity")
        XCTAssertEqual(fade.duration, 0.1, accuracy: 0.0001)
    }

    // MARK: - Digit roll

    private func rollLayer(_ text: String) -> APSKDigitRollLayer {
        let font = CTFontCreateUIFontForLanguage(.system, 20, nil)!
        let layer = APSKDigitRollLayer(style: APSKDigitRollTextStyle(
            font: font, color: CGColor(gray: 0, alpha: 1),
            textRect: CGRect(x: 0, y: 0, width: 120, height: 30), alignment: .center))
        layer.frame = CGRect(x: 0, y: 0, width: 120, height: 30)
        layer.setText(text)
        return layer
    }

    private func animatedCharacters(_ layer: APSKDigitRollLayer) -> [CALayer] {
        (layer.sublayers ?? []).filter { $0.animation(forKey: APSKDigitRollLayer.moveKey) != nil }
    }

    func testOnlyTheChangedDigitRolls() throws {
        let layer = rollLayer("19")
        layer.roll(to: "18", upward: false, side: -1, reduceMotion: false)
        XCTAssertEqual(layer.text, "18")
        // The 8 arrives and the 9 leaves; the 1 stays still.
        XCTAssertEqual(animatedCharacters(layer).count, 2)
        let move = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: animatedCharacters(layer).first?.animation(forKey: APSKDigitRollLayer.moveKey)))
        XCTAssertEqual(move.keyPath, "transform")
        XCTAssertEqual(Double(move.stiffness), AssetPipelineMotion.springSnappy.stiffness, accuracy: 0.001)
        // The fade rides the same spring, in the same group.
        for character in animatedCharacters(layer) {
            let group = try XCTUnwrap(character.animation(forKey: APSKDigitRollLayer.moveKey) as? CAAnimationGroup)
            let fade = try XCTUnwrap(group.animations?.first { ($0 as? CASpringAnimation)?.keyPath == "opacity" } as? CASpringAnimation)
            XCTAssertEqual(fade.duration, move.duration, accuracy: 0.0001)
            XCTAssertEqual(group.duration, move.duration, accuracy: 0.0001)
            XCTAssertEqual(fade.toValue as? Float, character.opacity, "the fade ends at the model opacity")
        }
    }

    func testTheLeavingCharacterMovesFromItsPlaceOut() throws {
        let layer = rollLayer("4")
        layer.roll(to: "5", upward: true, side: 0, reduceMotion: false)
        let leaving = try XCTUnwrap((layer.sublayers ?? []).first { ($0 as? CAShapeLayer)?.opacity == 0 })
        let move = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: leaving.animation(forKey: APSKDigitRollLayer.moveKey)))
        let from = try XCTUnwrap(move.fromValue as? NSValue).caTransform3DValue
        let to = try XCTUnwrap(move.toValue as? NSValue).caTransform3DValue
        XCTAssertTrue(CATransform3DIsIdentity(from), "the 4 leaves from where it stood")
        XCTAssertFalse(CATransform3DIsIdentity(to), "and ends out of the line")
        XCTAssertEqual(move.duration, AssetPipelineMotion.springSnappy.settleDuration, accuracy: 0.0001)
    }

    func testRepeatedRollsReuseTheSpringButNotTheAnimation() throws {
        let layer = rollLayer("1")
        layer.roll(to: "2", upward: true, side: 0, reduceMotion: false)
        let first = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: animatedCharacters(layer).first?.animation(forKey: APSKDigitRollLayer.moveKey)))
        layer.roll(to: "3", upward: true, side: 0, reduceMotion: false)
        let arriving = try XCTUnwrap((layer.sublayers ?? []).last { ($0 as? CAShapeLayer)?.opacity == 1 })
        let second = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: arriving.animation(forKey: APSKDigitRollLayer.moveKey)))
        XCTAssertEqual(Double(second.damping), AssetPipelineMotion.springSnappy.damping, accuracy: 0.001)
        XCTAssertEqual(Double(second.mass), 1, accuracy: 0.0001)
        XCTAssertEqual(second.duration, first.duration, accuracy: 0.0001)
        XCTAssertFalse(first === second, "each move is its own copy of the spring")
    }

    func testNumbersReadOnlyAsciiDigitsADotAndALeadingMinus() {
        XCTAssertEqual(APSKDigitRollEffect.number(in: "Row 3 · item 21"), 321)
        XCTAssertEqual(APSKDigitRollEffect.number(in: "-$1,045.50"), -1045.5)
        XCTAssertNil(APSKDigitRollEffect.number(in: "Taps"))
    }

    func testARollUpArrivesFromBelowAndARollDownFromAbove() throws {
        for upward in [true, false] {
            let layer = rollLayer("4")
            layer.roll(to: upward ? "5" : "3", upward: upward, side: 0, reduceMotion: false)
            let arriving = try XCTUnwrap((layer.sublayers ?? []).first { ($0 as? CAShapeLayer)?.opacity == 1 })
            let move = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: arriving.animation(forKey: APSKDigitRollLayer.moveKey)))
            let from = try XCTUnwrap(move.fromValue as? NSValue).caTransform3DValue
            // This layer is y-up (not flipped): below is a negative y.
            if upward {
                XCTAssertLessThan(from.m42, 0, "a roll up arrives from below")
            } else {
                XCTAssertGreaterThan(from.m42, 0, "a roll down arrives from above")
            }
        }
    }

    func testCharactersAreMatchedFromTheRight() {
        let layer = rollLayer("9")
        layer.roll(to: "10", upward: true, side: 1, reduceMotion: false)
        XCTAssertEqual(layer.characterFrames.map(\.0), ["1", "0"])
        // Both places change: the ones (9 to 0) and a new tens wheel.
        XCTAssertEqual(animatedCharacters(layer).count, 3)
    }

    func testDigitsKeepEqualWidths() {
        let layer = rollLayer("10")
        let widths = layer.characterFrames.map { $0.1.width }
        XCTAssertEqual(widths[0], widths[1], accuracy: 0.01)
    }

    func testReduceMotionCrossFadesTheChangedDigits() {
        let layer = rollLayer("7")
        layer.roll(to: "8", upward: true, side: 1, reduceMotion: true)
        XCTAssertTrue(animatedCharacters(layer).isEmpty, "nothing moves under Reduce Motion")
        let fades = (layer.sublayers ?? []).compactMap { $0.animation(forKey: APSKDigitRollLayer.fadeKey) as? CABasicAnimation }
        XCTAssertEqual(fades.count, 2)
        for fade in fades { XCTAssertEqual(fade.duration, 0.1, accuracy: 0.0001) }
    }

    func testTheDirectionFollowsTheNumberUnlessHeld() {
        XCTAssertTrue(APSKDigitRollEffect.changeGoesUp(from: "$36", to: "$45"))
        XCTAssertFalse(APSKDigitRollEffect.changeGoesUp(from: "$1,045", to: "$999"))
        XCTAssertTrue(APSKDigitRollDirection.up.rollsUpward(changeGoesUp: false))
        XCTAssertFalse(APSKDigitRollDirection.down.rollsUpward(changeGoesUp: true))
        XCTAssertTrue(APSKDigitRollDirection.followChange.rollsUpward(changeGoesUp: true))
    }

    // MARK: - AppKit

    #if os(macOS)
    func testTheDigitRollDrawsOverAnAppKitLabelAndRollsItsNewText() throws {
        let (field, state) = APSKAppKitLabel.make(text: "$45", overrides: LabelOverrides())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 20)
        field.wantsLayer = true
        let layer = try XCTUnwrap(field.layer)
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: layer)
        let roll = try XCTUnwrap(effect.rollLayer)
        XCTAssertEqual(roll.text, "$45")
        XCTAssertEqual(field.textColor, .clear, "the field keeps its text but the roll draws it")
        state.apskSetText("$36")
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.text, "$36")
        XCTAssertEqual(field.stringValue, "$36", "VoiceOver still reads the real text")
        APSKEffectHost.detachAll(from: layer)
        XCTAssertNotEqual(field.textColor, .clear)
    }

    /// A rolled label whose new text keeps its size (a number changing digit
    /// for digit) takes it with no constraint pass, layout or redraw.
    func testARolledLabelTakesSameSizeTextWithNoLayoutOrDrawing() throws {
        let (field, state) = APSKAppKitLabel.make(text: "Row 3 · item 28", overrides: LabelOverrides())
        let label = try XCTUnwrap(field as? APSKWrappingLabelField)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 40), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView?.addSubview(field)
        field.frame = NSRect(x: 0, y: 0, width: 200, height: 20)
        field.wantsLayer = true
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: try XCTUnwrap(field.layer))
        let roll = try XCTUnwrap(effect.rollLayer)
        let tabular = try XCTUnwrap(field.font)
        XCTAssertEqual(CTFontGetSize(tabular), CTFontGetSize(roll.textStyle.font), accuracy: 0.01)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let measured = label.textMeasurements
        state.apskSetText("Row 3 · item 29")
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(field.stringValue, "Row 3 · item 29", "VoiceOver reads the new text")
        XCTAssertEqual(roll.text, "Row 3 · item 29")
        XCTAssertFalse(field.needsLayout)
        XCTAssertFalse(field.needsUpdateConstraints)
        XCTAssertFalse(field.needsDisplay)
        XCTAssertEqual(label.textMeasurements, measured, "the field's own text is not measured again")
        XCTAssertEqual(label.inPlaceMeasurements, 0, "digits swapped for equal-width digits are not typeset to check")
        state.apskSetText("Row 4 · item 30")
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.text, "Row 4 · item 30")
        XCTAssertFalse(field.needsUpdateConstraints)
        XCTAssertEqual(label.textMeasurements, measured, "a second digit change is not measured either")
        XCTAssertEqual(label.inPlaceMeasurements, 0)
        // A same-length change that is not digit for digit is typeset once
        // to check its size.
        state.apskSetText("Row 4 · item 3a")
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.text, "Row 4 · item 3a")
        XCTAssertEqual(label.inPlaceMeasurements, 1)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        XCTAssertEqual(label.intrinsicContentSize.width, ceil(label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: 10_000, height: 10_000)).width - label.alignmentRectInsets.left - label.alignmentRectInsets.right), accuracy: 0.5, "the size the label reports is its text's")
        // Text that grows takes the ordinary path: the label is measured
        // again and laid out at its new size.
        state.apskSetText("Row 3 · item 100")
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertTrue(field.needsUpdateConstraints)
        XCTAssertEqual(roll.text, "Row 3 · item 100")
        APSKEffectHost.detachAll(from: try XCTUnwrap(field.layer))
        XCTAssertNotEqual(field.textColor, .clear)
    }

    func testOnlyADigitForDigitChangeSkipsTheSizeCheck() {
        XCTAssertTrue(APSKWrappingLabelField.changesOnlyDigits(from: "Row 3 · item 29", to: "Row 4 · item 30"))
        XCTAssertTrue(APSKWrappingLabelField.changesOnlyDigits(from: "$45", to: "$45"))
        XCTAssertFalse(APSKWrappingLabelField.changesOnlyDigits(from: "item 29", to: "item 2a"), "a letter is typeset")
        XCTAssertFalse(APSKWrappingLabelField.changesOnlyDigits(from: "9", to: "10"), "a new digit widens the text")
        XCTAssertFalse(APSKWrappingLabelField.changesOnlyDigits(from: "1,045", to: "1.045"), "punctuation is typeset")
        XCTAssertFalse(APSKWrappingLabelField.changesOnlyDigits(from: "é1", to: "e11"))
    }

    /// The field measures with the roll's equal-width digits while the roll
    /// is on, and gets its own font back after.
    func testARolledLabelMeasuresWithEqualWidthDigitsUntilTheRollLeaves() throws {
        let (field, _) = APSKAppKitLabel.make(text: "11", overrides: LabelOverrides())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 20)
        field.wantsLayer = true
        let original = try XCTUnwrap(field.font)
        let layer = try XCTUnwrap(field.layer)
        APSKEffectHost.attach(APSKDigitRollEffect(direction: .followChange), named: APSKDigitRollEffect.effectName, to: layer)
        let ones = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 1000, height: 100)).width ?? 0
        field.stringValue = "88"
        let eights = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 1000, height: 100)).width ?? 0
        XCTAssertEqual(ones, eights, accuracy: 0.01, "equal-width digits")
        APSKEffectHost.detachAll(from: layer)
        XCTAssertEqual(field.font, original)
    }

    func testTheCheckboxDrawsItsMarkWhenThePersonChecksIt() throws {
        let overrides = ToggleOverrides()
        overrides.toggleStyle = "checkbox"
        let (view, _) = APSKAppKitToggleFactory.make(label: "Email me", isOn: false, overrides: overrides, actionToken: 0)
        let checkbox = try XCTUnwrap(view.control as? APSKDrawnCheckbox)
        XCTAssertEqual(checkbox.title, "Email me")
        XCTAssertEqual(checkbox.markLayer.strokeEnd, 0)
        checkbox.state = .on
        view.flipped(checkbox)
        XCTAssertEqual(checkbox.markLayer.strokeEnd, 1)
        let draw = try XCTUnwrap(checkbox.markLayer.animation(forKey: APSKStrokeDraw.animationKey))
        XCTAssertEqual(draw.duration, AssetPipelineMotion.durationBase, accuracy: 0.0001)
    }

    // The native side of the web's `data-ap-icon-draw` owner mark: under
    // Reduce Motion the checked mark keeps its 100 ms cross-fade.
    func testUnderReduceMotionACheckedMarkCrossFadesForTheWholeWindow() throws {
        let overrides = ToggleOverrides()
        overrides.toggleStyle = "checkbox"
        let (view, _) = APSKAppKitToggleFactory.make(label: "Email me", isOn: false, overrides: overrides, actionToken: 0)
        let checkbox = try XCTUnwrap(view.control as? APSKDrawnCheckbox)
        checkbox.reducesMotion = { true }
        checkbox.state = .on
        view.flipped(checkbox)
        XCTAssertEqual(checkbox.markLayer.strokeEnd, 1)
        XCTAssertNil(checkbox.markLayer.animation(forKey: APSKStrokeDraw.animationKey))
        let fade = try XCTUnwrap(checkbox.markLayer.animation(forKey: kCATransition) as? CATransition)
        XCTAssertEqual(fade.type, .fade)
        XCTAssertEqual(fade.duration, APSKEffectEnvironment.reducedMotionCrossFadeDuration, accuracy: 0.0001)
    }

    func testACheckboxSetByCrystalJumpsWithoutMotion() throws {
        let overrides = ToggleOverrides()
        overrides.toggleStyle = "checkbox"
        let (view, state) = APSKAppKitToggleFactory.make(label: "Email me", isOn: false, overrides: overrides, actionToken: 0)
        let checkbox = try XCTUnwrap(view.control as? APSKDrawnCheckbox)
        state.apskSetValueProgrammatically(true)
        XCTAssertEqual(checkbox.state, .on)
        XCTAssertEqual(checkbox.markLayer.strokeEnd, 1)
        XCTAssertNil(checkbox.markLayer.animation(forKey: APSKStrokeDraw.animationKey))
    }

    func testAFailedCheckUndrawsOverTheRevertWindowAndTurnsTheBorderRed() throws {
        let overrides = ToggleOverrides()
        overrides.toggleStyle = "checkbox"
        let (view, state) = APSKAppKitToggleFactory.make(label: "Share", isOn: false, overrides: overrides, actionToken: 0)
        let checkbox = try XCTUnwrap(view.control as? APSKDrawnCheckbox)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.contentView?.addSubview(view)
        state.actionPhase.runsActions = true
        checkbox.state = .on
        view.flipped(checkbox)
        state.actionPhase.finish(.failure, message: "Could not reach the server")
        state.apskSetValueProgrammatically(false)
        XCTAssertEqual(checkbox.markLayer.strokeEnd, 0)
        let undraw = try XCTUnwrap(checkbox.markLayer.animation(forKey: APSKStrokeDraw.animationKey))
        XCTAssertEqual(undraw.duration, AssetPipelineMotion.durationSlow, accuracy: 0.0001)
        XCTAssertTrue(checkbox.showsError)
        XCTAssertEqual(checkbox.boxLayer.borderColor, NSColor.systemRed.cgColor)
        window.contentView = nil
    }

    func testTheCheckboxFocusRingFollowsTheBox() throws {
        let checkbox = APSKDrawnCheckbox(title: "Email me")
        checkbox.frame = NSRect(origin: .zero, size: checkbox.intrinsicContentSize)
        checkbox.layoutSubtreeIfNeeded()
        XCTAssertEqual(checkbox.focusRingMaskBounds.width, APSKDrawnCheckbox.boxSide, accuracy: 0.01)
        XCTAssertEqual(checkbox.boxLayer.frame.width, APSKDrawnCheckbox.boxSide, accuracy: 0.01)
    }

    func testStepperRowsShareOneMeasureOfTheStepper() throws {
        let first = APSKAppKitStepperFactory.make(label: "Guests", value: 9, minimum: 0, maximum: 99,
                                                  overrides: StepperOverrides(), actionToken: 0)
        let second = APSKAppKitStepperFactory.make(label: "Guests", value: 42, minimum: 0, maximum: 99,
                                                   overrides: StepperOverrides(), actionToken: 0)
        XCTAssertEqual(first.intrinsicContentSize, second.intrinsicContentSize)
        first.frame = NSRect(origin: .zero, size: first.intrinsicContentSize)
        first.layoutSubtreeIfNeeded()
        XCTAssertEqual(first.stepper.frame.size, first.stepper.intrinsicContentSize, "the shared measure is the stepper's own size")
        XCTAssertLessThanOrEqual(first.stepper.frame.maxX, first.bounds.maxX + 0.5)
        XCTAssertGreaterThan(first.valueField.frame.width, 0)
    }

    func testARollingLabelPicksUpANewFontWithItsNextText() throws {
        let (field, state) = APSKAppKitLabel.make(text: "12", overrides: LabelOverrides())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 24)
        field.wantsLayer = true
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: try XCTUnwrap(field.layer))
        let roll = try XCTUnwrap(effect.rollLayer)
        state.apskSetText("13")
        APSKDigitRollEffect.startPendingRolls()
        let bigger = NSFont.systemFont(ofSize: 20)
        field.font = bigger
        state.apskSetText("14")
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(CTFontGetSize(roll.textStyle.font), 20, accuracy: 0.01)
        XCTAssertEqual(roll.text, "14")
    }

    func testCharactersThatLeftAreReusedNotPiledUp() throws {
        let layer = rollLayer("10")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 160, height: 60), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.addSublayer(layer)
        for value in 11...16 {
            layer.roll(to: String(value), upward: true, side: 0, reduceMotion: false)
            CATransaction.flush()
            RunLoop.main.run(until: Date().addingTimeInterval(AssetPipelineMotion.springSnappy.settleDuration + 0.1))
        }
        XCTAssertEqual(layer.text, "16")
        let shown = (layer.sublayers ?? []).filter { !$0.isHidden && $0.opacity > 0 }
        XCTAssertEqual(shown.count, 2, "only the two characters of 16 are showing")
        // The two characters, the 5 that just left, and the spares.
        XCTAssertLessThanOrEqual((layer.sublayers ?? []).count, 3 + APSKDigitRollLayer.spareLimit)
        XCTAssertEqual(layer.characterFrames.map { $0.0 }, ["1", "6"])
    }

    func testAReusedLayerArrivesWithItsNewCharacterInOneTransaction() throws {
        let layer = rollLayer("10")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 160, height: 60), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.addSublayer(layer)
        layer.roll(to: "11", upward: true, side: 0, reduceMotion: false)
        CATransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(AssetPipelineMotion.springSnappy.settleDuration + 0.1))
        // The 0 has left and rests out of the line; the next roll reuses its
        // layer for the 2.
        let before = Set((layer.sublayers ?? []).map { ObjectIdentifier($0) })
        layer.roll(to: "12", upward: true, side: 0, reduceMotion: false)
        let arriving = try XCTUnwrap((layer.sublayers ?? []).first { ($0 as? CAShapeLayer)?.opacity == 1 && $0.animation(forKey: APSKDigitRollLayer.moveKey) != nil })
        XCTAssertTrue(before.contains(ObjectIdentifier(arriving)), "the layer of the 0 is reused")
        // Its model is at its place, with the 2's outline and its move, the
        // moment the roll returns: nothing showed it earlier on its own.
        let frames = layer.characterFrames
        XCTAssertEqual(frames.map { $0.0 }, ["1", "2"])
        XCTAssertEqual(arriving.frame, frames[1].1)
        XCTAssertTrue(CATransform3DIsIdentity(arriving.transform))
        XCTAssertNotNil(APSKDigitRollLayer.moveSpring(in: arriving.animation(forKey: APSKDigitRollLayer.moveKey)))
        let expected = rollLayer("12")
        let expectedPath = try XCTUnwrap((expected.sublayers?.last as? CAShapeLayer)?.path)
        XCTAssertEqual((arriving as? CAShapeLayer)?.path?.boundingBoxOfPath, expectedPath.boundingBoxOfPath)
    }

    func testARollingLabelResizedWithoutAFrameChangeRollsInItsNewBox() throws {
        let (field, state) = APSKAppKitLabel.make(text: "12", overrides: LabelOverrides())
        field.alignment = .center
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 24)
        field.wantsLayer = true
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: try XCTUnwrap(field.layer))
        let roll = try XCTUnwrap(effect.rollLayer)
        state.apskSetText("13")
        APSKDigitRollEffect.startPendingRolls()
        // AppKit posts no frame change for setFrameSize(_:).
        field.setFrameSize(NSSize(width: 200, height: 24))
        state.apskSetText("14")
        APSKDigitRollEffect.startPendingRolls()
        let expected = try XCTUnwrap(field.cell?.titleRect(forBounds: field.bounds))
        XCTAssertEqual(roll.textStyle.textRect, expected)
    }

    func testARollingLabelFollowsTheAppearanceItIsShownIn() throws {
        let (field, state) = APSKAppKitLabel.make(text: "12", overrides: LabelOverrides())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 24)
        field.wantsLayer = true
        field.appearance = NSAppearance(named: .aqua)
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: try XCTUnwrap(field.layer))
        let roll = try XCTUnwrap(effect.rollLayer)
        let light = roll.textStyle.color
        field.appearance = NSAppearance(named: .darkAqua)
        state.apskSetText("13")
        APSKDigitRollEffect.startPendingRolls()
        let dark = roll.textStyle.color
        XCTAssertNotEqual(light, dark, "the label color resolves for dark")
        field.appearance = NSAppearance(named: .aqua)
        state.apskSetText("14")
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.textStyle.color, light)
    }

    /// A rolled label's new text rolls from the turn's pre-commit start, not
    /// inside the change: the host holds its new text at once, and the roll
    /// begins before the run loop's next commit.
    func testARollStartsBeforeTheCommitOfTheTurnThatChangedTheText() throws {
        let (field, state) = APSKAppKitLabel.make(text: "41", overrides: LabelOverrides())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 20)
        field.wantsLayer = true
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: try XCTUnwrap(field.layer))
        let roll = try XCTUnwrap(effect.rollLayer)
        state.apskSetText("42")
        XCTAssertEqual(field.stringValue, "42", "the host takes its text in the change")
        XCTAssertTrue(APSKDigitRollEffect.hasPendingRolls)
        state.apskSetText("43")
        // What the turn's commit takes: read by an observer after the
        // rolls' start (1999500) and before Core Animation's commit
        // (2000000). This label is in no window, so after the commit its
        // character layers' animations are not a fact about the screen.
        var seenBeforeCommit: (text: String, moving: Int)?
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let reader = CFRunLoopObserverCreateWithHandler(nil, activities, false, APSKDigitRollEffect.startOrder + 100) { _, _ in
            let moving = (roll.sublayers ?? []).filter { $0.animation(forKey: APSKDigitRollLayer.moveKey) != nil }
            seenBeforeCommit = (roll.text, moving.count)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), reader, .commonModes)
        CFRunLoopRunInMode(.defaultMode, 0.01, true)
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), reader, .commonModes)
        XCTAssertFalse(APSKDigitRollEffect.hasPendingRolls, "the turn started the waiting roll")
        let seen = try XCTUnwrap(seenBeforeCommit, "the turn reached the commit")
        XCTAssertEqual(seen.text, "43", "one roll, to the turn's last text, before the commit")
        XCTAssertEqual(seen.moving, 2, "the 1 leaves and the 3 arrives, before the commit")
    }

    /// A change made after the run loop's pass returned (where AppKit
    /// handles a tap) waits for the next pass's start, as every change in
    /// the tap's patch does: the in-commit window closed with the commit.
    func testAChangeAfterARunLoopPassWaitsForTheNextStart() throws {
        let (field, state) = APSKAppKitLabel.make(text: "41", overrides: LabelOverrides())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 20)
        field.wantsLayer = true
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: try XCTUnwrap(field.layer))
        let roll = try XCTUnwrap(effect.rollLayer)
        state.apskSetText("42")
        CFRunLoopRunInMode(.defaultMode, 0.01, true)
        XCTAssertFalse(APSKDigitRollEffect.rollsStartedThisTurn, "the commit's end closed the window")
        state.apskSetText("43")
        XCTAssertTrue(APSKDigitRollEffect.hasPendingRolls, "a change between passes waits")
        XCTAssertEqual(roll.text, "42")
        state.apskSetText("44")
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.text, "44", "one roll to the last text")
    }

    /// A change made inside Core Animation's commit, after the turn's rolls
    /// started (AppKit's layout, a commit handler), rolls at once instead of
    /// waiting for the next pass.
    func testAChangeInsideTheCommitRollsAtOnce() throws {
        let (field, state) = APSKAppKitLabel.make(text: "41", overrides: LabelOverrides())
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 20)
        field.wantsLayer = true
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: try XCTUnwrap(field.layer))
        let roll = try XCTUnwrap(effect.rollLayer)
        state.apskSetText("42")
        var seen: (queued: Bool, text: String)?
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let changer = CFRunLoopObserverCreateWithHandler(nil, activities, false, APSKDigitRollEffect.startOrder + 300) { _, _ in
            state.apskSetText("43")
            seen = (APSKDigitRollEffect.hasPendingRolls, roll.text)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), changer, .commonModes)
        CFRunLoopRunInMode(.defaultMode, 0.01, true)
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), changer, .commonModes)
        let inCommit = try XCTUnwrap(seen, "the pass reached the observer")
        XCTAssertFalse(inCommit.queued, "a change inside the commit does not wait")
        XCTAssertEqual(inCommit.text, "43", "it rolled at once")
        XCTAssertFalse(APSKDigitRollEffect.rollsStartedThisTurn, "the window closed after the commit")
    }

    /// Row 78: a tap patches 40 steppers, and every roll starts at the end
    /// of the patch (`apsk_value_motion_start_pending_rolls`), inside the
    /// transaction that carries the patch's own layer changes, so the tap
    /// commits once. Two changes to one value in the patch still roll once,
    /// to the last text, and the run-loop observer finds nothing left to
    /// start (no second, top-level commit of its own).
    func testAPatchStartsItsRollsInsideItsOwnTransaction() throws {
        let views = (0..<40).map { _ -> APSKAppKitStepperView in
            let view = APSKAppKitStepperFactory.make(label: "", value: 9, minimum: 0, maximum: 99,
                                                     overrides: StepperOverrides(), actionToken: 0)
            view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
            view.layoutSubtreeIfNeeded()
            return view
        }
        let rolls = try views.map { try XCTUnwrap($0.roll.rollLayer) }
        func movingCount(_ roll: APSKDigitRollLayer) -> Int {
            (roll.sublayers ?? []).filter { $0.animation(forKey: APSKDigitRollLayer.moveKey) != nil }.count
        }
        // The fallback observer's view of the queue, just before its start
        // order, on the same run-loop activities.
        var queuedAtFallback: [Bool] = []
        let activities = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue
        let reader = CFRunLoopObserverCreateWithHandler(nil, activities, true, APSKDigitRollEffect.startOrder - 100) { _, _ in
            queuedAtFallback.append(APSKDigitRollEffect.hasPendingRolls)
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), reader, .commonModes)
        defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), reader, .commonModes) }

        // The patch's transaction (the update cycle's, in the app).
        CATransaction.begin()
        for view in views {
            view.roll.prepareNextRoll(changeGoesUp: true, side: 1)
            view.show(10)
            view.show(11)
        }
        XCTAssertTrue(APSKDigitRollEffect.hasPendingRolls, "the patch's changes wait for its end")
        XCTAssertTrue(rolls.allSatisfy { $0.text == "9" && movingCount($0) == 0 }, "nothing rolls inside the patch body")
        apskValueMotionStartPendingRolls()
        XCTAssertFalse(APSKDigitRollEffect.hasPendingRolls, "the patch's end started every roll")
        for roll in rolls {
            XCTAssertEqual(roll.text, "11", "one roll, to the last text")
            // 9 to 11 in one roll: the 9 leaves and two 1s arrive. Two rolls
            // (9 to 10 to 11) would also move the 0.
            XCTAssertEqual(movingCount(roll), 3, "one roll per label")
        }
        CATransaction.commit()

        CFRunLoopRunInMode(.defaultMode, 0.01, true)
        XCTAssertFalse(queuedAtFallback.isEmpty, "the pass reached the fallback observer")
        XCTAssertFalse(queuedAtFallback.contains(true), "the fallback had no roll to start")
    }

    /// A list reusing a row view shows the new row's text at once and drops
    /// a roll that was waiting from earlier in the turn, with the arrow that
    /// steered it: a plain change after the jump rolls the way its own
    /// numbers go.
    func testAReusedRowJumpsAtOnceAndDropsAWaitingRoll() throws {
        let view = APSKAppKitStepperFactory.make(label: "", value: 9, minimum: 0, maximum: 99,
                                                 overrides: StepperOverrides(), actionToken: 0)
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        let roll = try XCTUnwrap(view.roll.rollLayer)
        view.roll.prepareNextRoll(changeGoesUp: false, side: -1)
        view.show(10)
        XCTAssertTrue(APSKDigitRollEffect.hasPendingRolls, "the minus step waits for the commit")
        apskValueMotionBeginShowingChangesAtOnce()
        view.show(30)
        apskValueMotionEndShowingChangesAtOnce()
        XCTAssertEqual(roll.text, "30", "the reused row shows its text in the patch")
        XCTAssertTrue((roll.sublayers ?? []).allSatisfy { ($0.animationKeys() ?? []).isEmpty }, "nothing rolls")
        view.show(31)
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.text, "31")
        let arriving = try XCTUnwrap((roll.sublayers ?? []).last { $0.animation(forKey: APSKDigitRollLayer.moveKey) != nil && $0.opacity == 1 })
        let move = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: arriving.animation(forKey: APSKDigitRollLayer.moveKey)))
        let from = try XCTUnwrap(move.fromValue as? NSValue).caTransform3DValue
        XCTAssertEqual(from.m42 > 0, roll.contentsAreFlipped(), "30 to 31 rolls up: the dropped minus steers nothing")
    }

    /// A rolled label moved or resized after its roll started (AppKit lays
    /// windows out inside Core Animation's commit, after the rolls start)
    /// draws in its new box in the same commit, with no further start.
    func testARollFollowsAFrameChangeAfterItStarts() throws {
        let (field, state) = APSKAppKitLabel.make(text: "Count 99", overrides: LabelOverrides())
        field.alignment = .center
        field.frame = NSRect(x: 0, y: 0, width: 80, height: 20)
        field.wantsLayer = true
        let layer = try XCTUnwrap(field.layer)
        let effect = APSKDigitRollEffect(direction: .followChange)
        APSKEffectHost.attach(effect, named: APSKDigitRollEffect.effectName, to: layer)
        let roll = try XCTUnwrap(effect.rollLayer)
        state.apskSetText("Count 100")
        APSKDigitRollEffect.startPendingRolls()
        field.frame = NSRect(x: 0, y: 0, width: 160, height: 20)
        XCTAssertFalse(APSKDigitRollEffect.hasPendingRolls, "a new box waits for nothing")
        XCTAssertEqual(roll.frame, layer.bounds)
        XCTAssertEqual(roll.textStyle.textRect, try XCTUnwrap(field.cell?.titleRect(forBounds: field.bounds)))
    }

    /// The arrow pressed steers its change even when a patch in the same
    /// turn sets the value the stepper already shows (which drops the
    /// stepper's hint before the roll starts).
    func testTheArrowPressedSteersARollThatStartsLater() throws {
        let view = APSKAppKitStepperFactory.make(label: "", value: 9, minimum: 0, maximum: 10,
                                                 overrides: StepperOverrides(), actionToken: 0)
        view.stepper.valueWraps = true
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        let roll = try XCTUnwrap(view.roll.rollLayer)
        // The values alone read 9 to 10 as up; the minus hint the stepper
        // captured with the change must roll it down.
        view.roll.prepareNextRoll(changeGoesUp: false, side: -1)
        view.show(10)
        view.show(10)
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.text, "10")
        let arriving = try XCTUnwrap((roll.sublayers ?? []).last { $0.animation(forKey: APSKDigitRollLayer.moveKey) != nil && $0.opacity == 1 })
        let move = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: arriving.animation(forKey: APSKDigitRollLayer.moveKey)))
        let from = try XCTUnwrap(move.fromValue as? NSValue).caTransform3DValue
        XCTAssertEqual(from.m42 > 0, !roll.contentsAreFlipped(), "the minus arrow rolls down")
    }

    func testTheStepperRollsTheWayTheArrowPoints() throws {
        let overrides = StepperOverrides()
        let view = APSKAppKitStepperFactory.make(label: "Guests", value: 9, minimum: 0, maximum: 99,
                                                 overrides: overrides, actionToken: 0)
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        let roll = try XCTUnwrap(view.roll.rollLayer)
        XCTAssertEqual(roll.text, "9")
        view.stepper.doubleValue = 10
        view.stepped(view.stepper)
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.text, "10")
        XCTAssertEqual(view.valueField.stringValue, "10")
        XCTAssertEqual(view.stepper.accessibilityValue() as? String, "10")
        // The 0 arrives from below: the arrow pressed was up.
        let arriving = try XCTUnwrap((roll.sublayers ?? []).last { $0.animation(forKey: APSKDigitRollLayer.moveKey) != nil && $0.opacity == 1 })
        let move = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: arriving.animation(forKey: APSKDigitRollLayer.moveKey)))
        let from = try XCTUnwrap(move.fromValue as? NSValue).caTransform3DValue
        let flipped = roll.contentsAreFlipped()
        XCTAssertEqual(from.m42 > 0, flipped, "a roll up arrives from below")
    }

    func testPlusThatWrapsPastAnOffGridMaximumStillRollsUp() throws {
        let view = APSKAppKitStepperFactory.make(label: "", value: 9, minimum: 0, maximum: 10,
                                                 overrides: StepperOverrides(), actionToken: 0)
        view.stepper.valueWraps = true
        view.stepper.increment = 3
        view.frame = NSRect(origin: .zero, size: view.intrinsicContentSize)
        view.layoutSubtreeIfNeeded()
        let roll = try XCTUnwrap(view.roll.rollLayer)
        // Plus from 9 would pass 10, so it wraps to 0: still the up arrow.
        view.stepper.doubleValue = 0
        view.stepped(view.stepper)
        APSKDigitRollEffect.startPendingRolls()
        XCTAssertEqual(roll.text, "0")
        let arriving = try XCTUnwrap((roll.sublayers ?? []).last { $0.animation(forKey: APSKDigitRollLayer.moveKey) != nil && $0.opacity == 1 })
        let move = try XCTUnwrap(APSKDigitRollLayer.moveSpring(in: arriving.animation(forKey: APSKDigitRollLayer.moveKey)))
        let from = try XCTUnwrap(move.fromValue as? NSValue).caTransform3DValue
        XCTAssertEqual(from.m42 > 0, roll.contentsAreFlipped(), "a wrap from plus rolls up")
    }

    func testTheValuesTellPlusFromMinusWhenNoEventDoes() {
        let view = APSKAppKitStepperFactory.make(label: "", value: 0, minimum: 0, maximum: 10,
                                                 overrides: StepperOverrides(), actionToken: 0)
        view.stepper.valueWraps = true
        view.stepper.increment = 3
        XCTAssertTrue(view.valuesSayUp(from: 3, to: 6))
        XCTAssertFalse(view.valuesSayUp(from: 6, to: 3))
        XCTAssertTrue(view.valuesSayUp(from: 9, to: 0), "plus wraps past the maximum")
        XCTAssertFalse(view.valuesSayUp(from: 0, to: 10), "minus wraps past the minimum")
        XCTAssertNil(view.pressedArrowIsUp(nil))
        // Without wrapping, plus that clamps at an off-grid maximum is still plus.
        view.stepper.valueWraps = false
        XCTAssertTrue(view.valuesSayUp(from: 9, to: 10))
    }

    func testAHeldStepperRollsOneWay() {
        let overrides = StepperOverrides()
        overrides.rollDirection = NSNumber(value: APSKDigitRollDirection.down.rawValue)
        let view = APSKAppKitStepperFactory.make(label: "", value: 5, minimum: 0, maximum: 9, overrides: overrides, actionToken: 0)
        XCTAssertEqual(view.roll.direction, .down)
    }

    func testAStepperWithDecimalStepsShowsItsDecimals() {
        let overrides = StepperOverrides()
        overrides.step = 0.5
        let view = APSKAppKitStepperFactory.make(label: "", value: 2.5, minimum: 0, maximum: 10, overrides: overrides, actionToken: 0)
        XCTAssertEqual(view.valueField.stringValue, "2.5")
        XCTAssertEqual(APSKAppKitStepperView.decimals(of: 1), 0)
        XCTAssertEqual(APSKAppKitStepperView.decimals(of: 0.25), 2)
    }

    func testAStepperWithAColorKeepsSwiftUI() {
        let overrides = StepperOverrides()
        overrides.backgroundColor = .red
        XCTAssertFalse(APSKAppKitStepperFactory.supports(overrides))
        XCTAssertTrue(APSKAppKitStepperFactory.supports(StepperOverrides()))
    }
    #endif
}
