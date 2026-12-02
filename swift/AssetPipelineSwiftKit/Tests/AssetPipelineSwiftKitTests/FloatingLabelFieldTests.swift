// FloatingLabelFieldTests — the floating label text field (effect survey
// row 11, AppKitLeaves/AppKitFloatingLabelField.swift): rest, focus, filled
// and unfocused, focus out, error, disabled and Reduce Motion, with the
// durations and curves each change adds checked against the motion tokens,
// and the C entry points the Crystal renderer, specs and lane call.

#if os(macOS)
import AppKit
import QuartzCore
import XCTest
@testable import AssetPipelineSwiftKit

/// A window (never shown) that can hold the focus, so the field's text
/// field can become first responder as it does in an app.
private final class FocusableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private func host(_ view: NSView) -> NSWindow {
    let window = FocusableWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
                                 styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
    window.contentView = content
    view.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: view.intrinsicContentSize)
    content.addSubview(view)
    content.layoutSubtreeIfNeeded()
    return window
}

private func controlPoints(_ function: CAMediaTimingFunction?) -> [Float] {
    guard let function else { return [] }
    var list: [Float] = []
    for index in 1...2 {
        var point: [Float] = [0, 0]
        function.getControlPoint(at: index, values: &point)
        list += point
    }
    return list
}

private func points(_ curve: APSKMotionCurve) -> [Float] {
    [Float(curve.x1), Float(curve.y1), Float(curve.x2), Float(curve.y2)]
}

final class FloatingLabelFieldTests: XCTestCase {
    private let timing = APSKFloatingLabelTiming.tokens

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    private func makeField(text: String = "", error: String? = nil, secure: Bool = false) -> APSKFloatingLabelField {
        let field = APSKFloatingLabelField(label: "Email", text: text, isSecure: secure, errorMessage: error, timing: timing)
        field.reducesMotion = { false }
        return field
    }

    private func basic(_ layer: CALayer, _ key: String) -> CABasicAnimation? {
        layer.animation(forKey: key) as? CABasicAnimation
    }

    func testTheTokensAreTheGuideTimings() {
        XCTAssertEqual(timing.focusIn, 0.150, accuracy: 0.0001)
        XCTAssertEqual(timing.focusInCurve, AssetPipelineMotion.easeOut)
        XCTAssertEqual(timing.focusOut, 0.080, accuracy: 0.0001)
        XCTAssertEqual(timing.focusOutCurve, AssetPipelineMotion.easeStandard)
        XCTAssertEqual(timing.error, 0.150, accuracy: 0.0001)
        XCTAssertEqual(timing.errorCurve, AssetPipelineMotion.easeOut)
        XCTAssertEqual(timing.disabled, 0.150, accuracy: 0.0001)
        XCTAssertEqual(timing.disabledCurve, AssetPipelineMotion.easeStandard)
        XCTAssertEqual(timing.reducedMotion, 0.1, accuracy: 0.0001)
    }

    func testTimingsRoundTripThroughTheCArray() {
        let values: [Double] = [0.2, 0.1, 0.2, 0.3, 0.4, 0.09, 0.5, 0.6, 0.7, 0.8, 0.25, 0, 0, 0.58, 1, 0.16, 0.25, 0.1, 0.25, 1, 0.12]
        XCTAssertEqual(values.count, APSKFloatingLabelTiming.valueCount)
        let read = values.withUnsafeBufferPointer { APSKFloatingLabelTiming(values: $0.baseAddress) }
        XCTAssertEqual(read.values, values)
        XCTAssertEqual(read.focusOutCurve, APSKMotionCurve(x1: 0.5, y1: 0.6, x2: 0.7, y2: 0.8))
        XCTAssertEqual(read.disabled, 0.16)
        XCTAssertEqual(read.disabledCurve, APSKMotionCurve(x1: 0.25, y1: 0.1, x2: 0.25, y2: 1))
        XCTAssertEqual(read.reducedMotion, 0.12)
        XCTAssertEqual(APSKFloatingLabelTiming(values: nil), .tokens)
    }

    func testRestsWithTheLabelInsideAndNoUnderline() {
        let field = makeField()
        let window = host(field)
        defer { window.close() }
        XCTAssertFalse(field.isLabelFloated)
        XCTAssertTrue(CATransform3DIsIdentity(field.labelLayer.transform))
        XCTAssertEqual(field.underlineScale, 0)
        XCTAssertEqual(field.frame.size, NSSize(width: 240, height: APSKFloatingLabelField.totalHeight))
        XCTAssertEqual(field.labelLayer.fontSize, APSKFloatingLabelField.bodyFontSize)
        XCTAssertEqual(field.underlineLayer.bounds.height, 2)
        XCTAssertEqual(field.ruleLayer.frame.height, 1)
        XCTAssertEqual(field.fillLayer.maskedCorners, [.layerMinXMinYCorner, .layerMaxXMinYCorner])
        XCTAssertEqual(field.underlineLayer.anchorPoint, CGPoint(x: 0.5, y: 0.5), "the underline grows from the center")
        XCTAssertEqual(field.palette().label, field.palette().rule, "the resting label is secondary text")
    }

    func testFocusFloatsTheLabelAndGrowsTheUnderlineOnTheFocusInTiming() {
        let field = makeField()
        let window = host(field)
        defer { window.close() }
        let frameBefore = field.frame
        XCTAssertTrue(window.makeFirstResponder(field.textField))
        XCTAssertTrue(field.isFocused)
        XCTAssertTrue(field.isLabelFloated)
        XCTAssertTrue(CATransform3DEqualToTransform(field.labelLayer.transform, APSKFloatingLabelField.floatedTransform))
        XCTAssertEqual(field.labelLayer.transform.m11, 0.75, accuracy: 0.0001, "scaled to 75 %, not a new font size")
        XCTAssertEqual(field.labelLayer.fontSize, APSKFloatingLabelField.bodyFontSize)
        XCTAssertEqual(field.underlineScale, 1)
        XCTAssertEqual(field.frame, frameBefore)

        let move = try? XCTUnwrap(basic(field.labelLayer, "transform"))
        XCTAssertEqual(move?.duration ?? 0, timing.focusIn, accuracy: 0.0001)
        XCTAssertEqual(controlPoints(move?.timingFunction), points(timing.focusInCurve))
        let grow = try? XCTUnwrap(basic(field.underlineLayer, "transform.scale.x"))
        XCTAssertEqual(grow?.fromValue as? CGFloat, 0)
        XCTAssertEqual(grow?.toValue as? CGFloat, 1)
        XCTAssertEqual(grow?.duration ?? 0, timing.focusIn, accuracy: 0.0001)
        XCTAssertEqual(controlPoints(grow?.timingFunction), points(timing.focusInCurve))
        let accent = field.palette().label
        XCTAssertEqual(field.labelLayer.foregroundColor, accent)
        let colorIn = basic(field.labelLayer, "foregroundColor")
        XCTAssertNotNil(colorIn, "the label's color fades to the accent")
        XCTAssertEqual(colorIn?.duration ?? 0, timing.focusIn, accuracy: 0.0001)
        XCTAssertEqual(controlPoints(colorIn?.timingFunction), points(timing.focusInCurve))
    }

    func testFocusOutReturnsTheLabelOnTheFocusOutTiming() {
        let field = makeField()
        let window = host(field)
        defer { window.close() }
        window.makeFirstResponder(field.textField)
        field.labelLayer.removeAllAnimations()
        field.underlineLayer.removeAllAnimations()
        window.makeFirstResponder(nil)
        XCTAssertFalse(field.isFocused)
        XCTAssertFalse(field.isLabelFloated)
        XCTAssertTrue(CATransform3DIsIdentity(field.labelLayer.transform))
        XCTAssertEqual(field.underlineScale, 0)
        let move = basic(field.labelLayer, "transform")
        XCTAssertEqual(move?.duration ?? 0, timing.focusOut, accuracy: 0.0001)
        XCTAssertEqual(controlPoints(move?.timingFunction), points(timing.focusOutCurve))
        let shrink = basic(field.underlineLayer, "transform.scale.x")
        XCTAssertEqual(shrink?.duration ?? 0, timing.focusOut, accuracy: 0.0001)
        XCTAssertEqual(controlPoints(shrink?.timingFunction), points(timing.focusOutCurve))
        let colorOut = basic(field.labelLayer, "foregroundColor")
        XCTAssertEqual(colorOut?.duration ?? 0, timing.focusOut, accuracy: 0.0001, "the color returns within the focus-out window")
        XCTAssertLessThanOrEqual(colorOut?.duration ?? 1, 0.1)
        XCTAssertEqual(controlPoints(colorOut?.timingFunction), points(timing.focusOutCurve))
    }

    func testAFilledFieldKeepsTheLabelUpWhenUnfocused() {
        let filled = makeField(text: "seth@example.com")
        let window = host(filled)
        defer { window.close() }
        XCTAssertTrue(filled.isLabelFloated)
        XCTAssertTrue(CATransform3DEqualToTransform(filled.labelLayer.transform, APSKFloatingLabelField.floatedTransform))
        XCTAssertEqual(filled.underlineScale, 0)

        window.makeFirstResponder(filled.textField)
        filled.labelLayer.removeAllAnimations()
        window.makeFirstResponder(nil)
        XCTAssertFalse(filled.isFocused)
        XCTAssertTrue(filled.isLabelFloated, "the label stays up while the field has text")
        XCTAssertNil(filled.labelLayer.animation(forKey: "transform"), "the label does not move")
        XCTAssertEqual(filled.underlineScale, 0)
    }

    func testTypingReportsTheTextAndKeepsTheLabelUp() {
        let field = makeField()
        var reported: [String] = []
        field.onTextChange = { reported.append($0) }
        let window = host(field)
        defer { window.close() }
        window.makeFirstResponder(field.textField)
        field.textField.stringValue = "s"
        field.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field.textField))
        XCTAssertEqual(reported, ["s"])
        window.makeFirstResponder(nil)
        XCTAssertTrue(field.isLabelFloated)
    }

    func testAnErrorTakesTheErrorColorAndShowsTheMessageWithoutTouchingTheText() {
        let field = makeField(text: "seth@")
        let window = host(field)
        defer { window.close() }
        field.setErrorMessage("Enter a full email address")
        XCTAssertEqual(field.errorMessage, "Enter a full email address")
        XCTAssertEqual(field.textField.stringValue, "seth@", "the text is never rewritten")
        XCTAssertEqual(field.messageField.stringValue, "Enter a full email address")
        XCTAssertEqual(field.textField.accessibilityHelp(), "Enter a full email address")
        var red: CGColor?
        field.effectiveAppearance.performAsCurrentDrawingAppearance { red = NSColor.systemRed.cgColor }
        XCTAssertEqual(field.labelLayer.foregroundColor, red)
        XCTAssertEqual(field.underlineLayer.backgroundColor, red)
        XCTAssertEqual(field.underlineScale, 1, "the error underline shows unfocused")
        let colorFade = basic(field.labelLayer, "foregroundColor")
        XCTAssertEqual(colorFade?.duration ?? 0, timing.error, accuracy: 0.0001)
        XCTAssertEqual(controlPoints(colorFade?.timingFunction), points(timing.errorCurve))
        XCTAssertEqual(basic(field.underlineLayer, "transform.scale.x")?.duration ?? 0, timing.error, accuracy: 0.0001)
        XCTAssertEqual(field.frame.size.height, APSKFloatingLabelField.totalHeight, "the message line was already there")

        field.setErrorMessage(nil)
        XCTAssertNil(field.errorMessage)
        XCTAssertEqual(field.messageField.stringValue, "")
        XCTAssertNil(field.textField.accessibilityHelp())
        XCTAssertEqual(field.underlineScale, 0)
    }

    func testDisabledDrawsAtHalfOpacityAndRefusesInput() {
        let field = makeField(text: "Locked")
        field.isEnabled = false
        XCTAssertEqual(field.alphaValue, 0.5, accuracy: 0.001)
        XCTAssertFalse(field.textField.isEnabled)
        XCTAssertNil(field.layer?.animation(forKey: "opacity"), "outside a window (at mount) it does not animate")
    }

    func testADisabledChangeCrossFadesOnTheDisabledTiming() {
        let field = makeField(text: "Locked")
        let window = host(field)
        defer { window.close() }
        field.isEnabled = false
        let fade = field.layer?.animation(forKey: "opacity") as? CABasicAnimation
        XCTAssertEqual(fade?.fromValue as? Float, 1)
        XCTAssertEqual(fade?.toValue as? Float, 0.5)
        XCTAssertEqual(fade?.duration ?? 0, timing.disabled, accuracy: 0.0001)
        XCTAssertEqual(controlPoints(fade?.timingFunction), points(timing.disabledCurve))
        field.layer?.removeAllAnimations()
        field.isEnabled = true
        XCTAssertEqual(field.alphaValue, 1, accuracy: 0.001)
        XCTAssertTrue(field.textField.isEnabled)
        XCTAssertEqual((field.layer?.animation(forKey: "opacity") as? CABasicAnimation)?.duration ?? 0, timing.disabled, accuracy: 0.0001)
    }

    func testReduceMotionCrossFadesInPlaceOfTheScaleAndSlide() {
        let field = makeField()
        field.reducesMotion = { true }
        let window = host(field)
        defer { window.close() }
        window.makeFirstResponder(field.textField)
        XCTAssertTrue(field.isLabelFloated)
        XCTAssertEqual(field.underlineScale, 1)
        XCTAssertNil(field.labelLayer.animation(forKey: "transform"))
        XCTAssertNil(field.underlineLayer.animation(forKey: "transform.scale.x"))
        let fade = field.contentLayer.animation(forKey: kCATransition) as? CATransition
        XCTAssertEqual(fade?.type, .fade)
        XCTAssertEqual(fade?.duration ?? 0, timing.reducedMotion, accuracy: 0.0001)
    }

    func testEnteringAWindowPreparesTheFieldEditorSoTheFirstFocusBuildsNone() {
        let field = makeField()
        let window = host(field)
        defer { window.close() }
        let responderBefore = window.firstResponder
        // The preparation runs on the main-queue turn after the field
        // enters the window, outside any input event.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(field.windowHasFieldEditor, "the field editor is ready before any focus")
        XCTAssertTrue(window.firstResponder === responderBefore, "preparing takes no focus")
        XCTAssertFalse(field.isFocused)
        let prepared = window.fieldEditor(false, for: field.textField)
        XCTAssertTrue(window.makeFirstResponder(field.textField))
        XCTAssertTrue(window.firstResponder === prepared, "the first focus uses the prepared editor; it builds none")
        XCTAssertTrue(window.fieldEditor(false, for: field.textField) === prepared)
        XCTAssertFalse(field.prepareFieldEditor(), "a focused field (or a window with an editor) prepares nothing")
    }

    func testTheFirstEditingSessionRunsOnAStandInWithoutFocusOrLeftoverViews() {
        let field = makeField(text: "kept")
        let window = host(field)
        defer { window.close() }
        XCTAssertTrue(field.prepareFieldEditor())
        let responderBefore = window.firstResponder
        let subviewsBefore = field.subviews.count
        XCTAssertTrue(field.prepareFirstEditingSession())
        let editor = window.fieldEditor(false, for: field.textField)
        XCTAssertTrue(window.firstResponder === responderBefore, "the session takes no focus")
        XCTAssertNil(editor?.superview, "the editor leaves the stand-in when the session ends")
        XCTAssertEqual(field.subviews.count, subviewsBefore, "the stand-in does not stay")
        XCTAssertEqual(field.text, "kept", "the field's own text is not touched")
        XCTAssertFalse(field.isFocused)
        XCTAssertTrue(window.makeFirstResponder(field.textField))
        XCTAssertTrue(window.firstResponder === editor, "the first focus uses the warmed editor")
        XCTAssertEqual(field.text, "kept")
        XCTAssertFalse(field.prepareFirstEditingSession(), "a focused field runs no session")
    }

    func testEnteringAWindowMakesTheProcessCaretOnceWithoutFocusOrLeftoverViews() throws {
        guard #available(macOS 14.0, *) else { throw XCTSkip("NSTextInsertionIndicator arrived in macOS 14") }
        let field = makeField()
        let subviewsBefore = field.subviews.count
        let window = host(field)
        defer { window.close() }
        let responderBefore = window.firstResponder
        // The caret is made on the turn after the field editor's turn.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(APSKFloatingLabelField.hasPreparedInsertionIndicator, "the process's first caret is made")
        XCTAssertTrue(window.firstResponder === responderBefore, "preparing takes no focus")
        XCTAssertFalse(field.isFocused)
        XCTAssertEqual(field.subviews.count, subviewsBefore, "the caret's holder does not stay in the field")
        let second = makeField()
        second.frame = NSRect(x: 20, y: 120, width: 240, height: APSKFloatingLabelField.totalHeight)
        window.contentView?.addSubview(second)
        XCTAssertFalse(second.prepareInsertionIndicator(), "once per process")
        XCTAssertTrue(window.makeFirstResponder(field.textField))
        XCTAssertTrue(field.isFocused, "the field still takes the focus after the warm-up")
    }

    func testOneFieldEditorServesEveryFieldInTheWindow() {
        let first = makeField()
        let window = host(first)
        defer { window.close() }
        let second = makeField()
        second.frame = NSRect(x: 20, y: 120, width: 240, height: APSKFloatingLabelField.totalHeight)
        window.contentView?.addSubview(second)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertTrue(second.windowHasFieldEditor)
        XCTAssertFalse(second.prepareFieldEditor(), "the window's editor already exists")
    }

    func testTheFieldDeclaresItsContentTypeSoAppKitSkipsTheAutoFillHeuristic() throws {
        guard #available(macOS 14.0, *) else { throw XCTSkip("the declared content types arrived in macOS 14") }
        // A field with no content type leaves AppKit's AutoFill heuristic to
        // build a suggestion window on each focus-in; a declared kind skips it.
        let cases: [(APSKTextContentKind, NSTextContentType?)] = [
            (.undeclared, nil), (.emailAddress, .emailAddress), (.url, .URL), (.telephoneNumber, .telephoneNumber),
        ]
        for (kind, contentType) in cases {
            let field = APSKFloatingLabelField(label: "Email", text: "", isSecure: false, errorMessage: nil,
                                               timing: timing, contentKind: kind)
            XCTAssertEqual(field.textField.contentType, contentType, "kind \(kind)")
            XCTAssertEqual(APSKTextContentKind(contentType: field.textField.contentType), kind)
        }
        let secure = APSKFloatingLabelField(label: "Password", text: "", isSecure: true, errorMessage: nil,
                                            timing: timing, contentKind: .emailAddress)
        XCTAssertEqual(secure.textField.contentType, .password, "a secure field is a password")
        XCTAssertNil(APSKTextContentKind(rawValue: 9), "an unknown raw value is no kind at the C entry")
    }

    func testTheCEntryPointsDriveAndReadTheField() throws {
        let values = APSKFloatingLabelTiming.tokens.values
        let pointer = values.withUnsafeBufferPointer { buffer in
            apskMakeAppKitFloatingLabelField("Email", "", nil, 0, 0, 0, buffer.baseAddress, "Email address", 1)
        }
        let field = Unmanaged<APSKFloatingLabelField>.fromOpaque(pointer).takeRetainedValue()
        let window = host(field)
        defer { window.close() }
        let raw = Unmanaged.passUnretained(field).toOpaque()
        var state = [Double](repeating: -1, count: 5)
        XCTAssertEqual(apskFloatingLabelFieldState(raw, &state), 1)
        XCTAssertEqual(state, [0, 0, 0, 0, 1])

        XCTAssertEqual(apskFloatingLabelFieldDriveFocus(raw, 1), APSKDriveStatus.drove.rawValue)
        XCTAssertEqual(apskFloatingLabelFieldDriveFocus(raw, 1), APSKDriveStatus.unchanged.rawValue)
        _ = apskFloatingLabelFieldState(raw, &state)
        XCTAssertEqual(state[0], 1)
        XCTAssertEqual(state[1], 1)
        XCTAssertEqual(state[2], 1)
        XCTAssertEqual(state[4], 0.75, accuracy: 0.0001)
        XCTAssertEqual(apskFloatingLabelFieldDriveFocus(raw, 0), APSKDriveStatus.drove.rawValue)
        _ = apskFloatingLabelFieldState(raw, &state)
        XCTAssertEqual(Array(state[0...2]), [0, 0, 0])

        XCTAssertEqual(apskFloatingLabelFieldSetError(raw, "Required"), APSKDriveStatus.drove.rawValue)
        _ = apskFloatingLabelFieldState(raw, &state)
        XCTAssertEqual(state[3], 1)
        XCTAssertEqual(apskFloatingLabelFieldSetError(raw, nil), APSKDriveStatus.drove.rawValue)

        var timings = [Double](repeating: 0, count: APSKFloatingLabelTiming.valueCount)
        XCTAssertEqual(apskFloatingLabelFieldTiming(raw, &timings), 1)
        XCTAssertEqual(timings, values)
        XCTAssertEqual(field.textField.accessibilityLabel(), "Email address")
        XCTAssertEqual(field.textField.contentType, APSKTextContentKind.emailAddress.contentType,
                       "kind 1 declares an email address")
        XCTAssertEqual(apskFloatingLabelFieldContentKind(raw), APSKTextContentKind.emailAddress.rawValue)

        let other = NSView()
        let otherRaw = Unmanaged.passUnretained(other).toOpaque()
        XCTAssertEqual(apskFloatingLabelFieldDriveFocus(otherRaw, 1), APSKDriveStatus.wrongView.rawValue)
        XCTAssertEqual(apskFloatingLabelFieldState(otherRaw, &state), 0)
    }

    func testASecureFieldHidesItsText() {
        let field = makeField(secure: true)
        XCTAssertTrue(field.textField is NSSecureTextField)
    }
}
#endif
