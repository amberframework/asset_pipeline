// AppKitCheckboxSliderTests — `UI::Checkbox` and `UI::Slider` mount as
// plain AppKit controls on macOS (AppKitLeaves/AppKitCheckboxEntry.swift,
// AppKitLeaves/AppKitSlider.swift), keep the SwiftUI facade for overrides
// they cannot draw, and behave as the facades did. None of these tests
// opens a window.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

private func isHosting(_ view: NSView) -> Bool {
    String(describing: type(of: view)).contains("HostingView")
}

/// Calls `apsk_make_appkit_checkbox` as Crystal does; returns the view and
/// the state it wrote (nil for the facade), both owned by the caller.
private func makeCheckbox(_ label: String, isChecked: Bool, overrides: CheckboxOverrides,
                          token: UInt64 = 0) -> (NSView, AnyObject?) {
    var state: UnsafeMutableRawPointer? = nil
    let pointer = label.withCString {
        apskMakeAppKitCheckbox($0, isChecked ? 1 : 0, Unmanaged.passUnretained(overrides).toOpaque(), token, &state)
    }
    let view = Unmanaged<NSView>.fromOpaque(pointer).takeRetainedValue()
    return (view, state.map { Unmanaged<AnyObject>.fromOpaque($0).takeRetainedValue() })
}

/// Calls `apsk_make_appkit_slider` as Crystal does.
private func makeSlider(value: Double, minimum: Double = 0, maximum: Double = 1,
                        overrides: SliderOverrides, token: UInt64 = 0) -> (NSView, AnyObject?) {
    var state: UnsafeMutableRawPointer? = nil
    let pointer = apskMakeAppKitSlider(value, minimum, maximum, Unmanaged.passUnretained(overrides).toOpaque(), token, &state)
    let view = Unmanaged<NSView>.fromOpaque(pointer).takeRetainedValue()
    return (view, state.map { Unmanaged<AnyObject>.fromOpaque($0).takeRetainedValue() })
}

/// Records what a control sends to Crystal through `CallbackBridge`.
private final class FiredValues {
    static var list: [(UInt64, Double)] = []
    static let record: @convention(c) (UInt64, Double) -> Void = { token, value in list.append((token, value)) }
}

final class AppKitCheckboxSliderTests: XCTestCase {
    override func setUp() {
        super.setUp()
        FiredValues.list = []
        APSKRuntime._installTestTrampoline(FiredValues.record)
    }

    override func tearDown() {
        APSKRuntime.clearBrandTint()
        super.tearDown()
    }

    // MARK: - Checkbox

    func testACheckboxIsTheToggleViewWithAnAppKitCheckbox() throws {
        let (view, state) = makeCheckbox("Option", isChecked: true, overrides: CheckboxOverrides())
        let toggle = try XCTUnwrap(view as? APSKAppKitToggleView)
        XCTAssertFalse(isHosting(view))
        let box = try XCTUnwrap(toggle.control as? NSButton)
        XCTAssertFalse(box is NSSwitch)
        // The box carries its own title after it, as SwiftUI's checkbox did.
        XCTAssertEqual(box.title, "Option")
        XCTAssertEqual(box.state, .on)
        XCTAssertNil(toggle.label)
        XCTAssertNotNil(state as? APSKAppKitToggleState)
    }

    func testACheckboxIsReadAsACheckboxByItsTitle() throws {
        let (view, _) = makeCheckbox("Remember me", isChecked: false, overrides: CheckboxOverrides())
        let box = try XCTUnwrap((view as? APSKAppKitToggleView)?.control)
        // The control answers VoiceOver through its cell, as every NSControl does.
        XCTAssertEqual(box.cell?.accessibilityRole(), .checkBox)
        XCTAssertEqual(box.accessibilityLabel(), "Remember me")
    }

    func testACheckboxTakesItsAccessibilityLabelAndIdentifier() throws {
        let overrides = CheckboxOverrides()
        overrides.apskAccessibilityLabel = "Remember this Mac"
        overrides.accessibilityIdentifier = "remember-mac"
        let (view, _) = makeCheckbox("Remember", isChecked: false, overrides: overrides)
        let box = try XCTUnwrap((view as? APSKAppKitToggleView)?.control)
        XCTAssertEqual(box.accessibilityLabel(), "Remember this Mac")
        XCTAssertEqual(box.accessibilityIdentifier(), "remember-mac")
    }

    func testAClickedCheckboxSendsItsNewValueOnce() throws {
        let (view, _) = makeCheckbox("Option", isChecked: false, overrides: CheckboxOverrides(), token: 41)
        let toggle = try XCTUnwrap(view as? APSKAppKitToggleView)
        let box = try XCTUnwrap(toggle.control as? NSButton)
        box.performClick(nil)
        XCTAssertEqual(box.state, .on)
        XCTAssertEqual(FiredValues.list.map(\.0), [41])
        XCTAssertEqual(FiredValues.list.map(\.1), [1.0])
        box.performClick(nil)
        XCTAssertEqual(FiredValues.list.map(\.1), [1.0, 0.0])
    }

    func testCrystalSettingTheCheckboxCallsNothingBack() throws {
        let (view, state) = makeCheckbox("Option", isChecked: false, overrides: CheckboxOverrides(), token: 7)
        let carrier = try XCTUnwrap(state as? APSKToggleValueCarrier)
        carrier.apskSetValueProgrammatically(true)
        XCTAssertEqual(((view as? APSKAppKitToggleView)?.control as? NSButton)?.state, .on)
        XCTAssertTrue(FiredValues.list.isEmpty)
    }

    func testAHiddenCheckboxKeepsItsSpaceAndTakesNoClicks() throws {
        let overrides = CheckboxOverrides()
        overrides.hidden = 1
        let (view, _) = makeCheckbox("Option", isChecked: false, overrides: overrides)
        let toggle = try XCTUnwrap(view as? APSKAppKitToggleView)
        XCTAssertEqual(toggle.alphaValue, 0)
        XCTAssertGreaterThan(toggle.intrinsicContentSize.width, 0)
        XCTAssertTrue(toggle.control.refusesFirstResponder)
    }

    func testACheckboxIsAsWideAsAStockAppKitCheckbox() throws {
        let (view, _) = makeCheckbox("Option", isChecked: true, overrides: CheckboxOverrides())
        let stock = NSButton(checkboxWithTitle: "Option", target: nil, action: nil)
        XCTAssertEqual(view.intrinsicContentSize, stock.intrinsicContentSize)
    }

    func testTheMeasuredOnceSizeMatchesAStockCheckboxForEveryTitle() {
        for title in ["", " ", "W", "Option", "Remember me", "Edit 39", "A much longer checkbox title", "Ünïcødé 漢字",
                      "👩‍👩‍👧 🇺🇸", "مرحبا بالعالم", "שלום", "สวัสดีครับ", "Two\nlines", "Three\nshort\nlines", "Para\u{2029}graph"] {
            let stock = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            // A title with a line break is measured by the button; the others by the stored chrome.
            let probe = NSButton(frame: .zero)
            APSKAppKitCheckboxMetrics.configure(probe, title: title)
            XCTAssertEqual(APSKAppKitCheckboxMetrics.size(of: probe, title: title), stock.intrinsicContentSize, "title \(title)")
            let (view, _) = makeCheckbox(title, isChecked: false, overrides: CheckboxOverrides())
            XCTAssertEqual(view.intrinsicContentSize, stock.intrinsicContentSize, "title \(title)")
        }
    }

    func testTheCheckboxIsBuiltAsCheckboxWithTitleBuildsIt() throws {
        let (view, _) = makeCheckbox("Option", isChecked: false, overrides: CheckboxOverrides())
        let box = try XCTUnwrap((view as? APSKAppKitToggleView)?.control as? NSButton)
        let stock = NSButton(checkboxWithTitle: "Option", target: nil, action: nil)
        XCTAssertEqual(box.bezelStyle, stock.bezelStyle)
        XCTAssertEqual(box.imageScaling, stock.imageScaling)
        XCTAssertEqual(box.lineBreakMode, stock.lineBreakMode)
        XCTAssertEqual(box.font, stock.font)
        XCTAssertEqual(box.imagePosition, stock.imagePosition)
        XCTAssertEqual(box.isBordered, stock.isBordered)
    }

    func testACheckboxWithAnOverrideItCannotDrawKeepsSwiftUI() {
        for set in [{ (o: CheckboxOverrides) in o.backgroundColor = .red },
                    { (o: CheckboxOverrides) in o.foregroundColor = .green },
                    { (o: CheckboxOverrides) in o.paddingTop = 4 },
                    { (o: CheckboxOverrides) in o.minWidth = 120 }] {
            let overrides = CheckboxOverrides()
            set(overrides)
            let (view, state) = makeCheckbox("Option", isChecked: false, overrides: overrides)
            XCTAssertTrue(isHosting(view))
            XCTAssertNil(state)
        }
    }

    // MARK: - Slider

    func testKnobFeedbackGrowsOnlyWhileHeldAndFadesWithReduceMotion() throws {
        let (view, _) = makeSlider(value: 0.5, overrides: SliderOverrides())
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        let rect = NSRect(x: 0, y: 0, width: 20, height: 20)
        XCTAssertEqual(slider.knobFrame(rect), rect)
        // Hold the animation clock still until the real timer has sampled
        // each point, even when the runner cannot deliver a frame in 50 ms.
        var now: CFTimeInterval = 0
        func advance(_ seconds: CFTimeInterval) {
            let previous = slider.feedbackAmount
            now += seconds
            let deadline = Date().addingTimeInterval(1)
            while slider.feedbackAmount == previous && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            XCTAssertNotEqual(slider.feedbackAmount, previous)
        }
        slider.setHeld(true, reduced: false) { now }
        advance(AssetPipelineMotion.durationInstant / 2)
        XCTAssertGreaterThan(slider.knobFrame(rect).width, 20)
        XCTAssertLessThan(slider.knobFrame(rect).width, 22)
        advance(AssetPipelineMotion.durationInstant / 2)
        XCTAssertEqual(slider.knobFrame(rect).width, 22)
        slider.setHeld(false, reduced: false) { now }
        advance(AssetPipelineMotion.durationInstant)
        XCTAssertEqual(slider.knobFrame(rect), rect)
        slider.setHeld(true, reduced: true) { now }
        advance(AssetPipelineMotion.durationReducedMotion)
        XCTAssertEqual(slider.knobFrame(rect), rect)
        XCTAssertLessThan(slider.knobAlpha, 1)
        slider.setHeld(false, reduced: true) { now }
        advance(AssetPipelineMotion.durationReducedMotion)
        XCTAssertEqual(slider.knobAlpha, 1, accuracy: 0.001)
    }


    func testASliderIsAnAppKitSliderWithItsValueAndRange() throws {
        let (view, state) = makeSlider(value: 0.6, overrides: SliderOverrides())
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        XCTAssertFalse(isHosting(view))
        XCTAssertEqual(slider.minValue, 0)
        XCTAssertEqual(slider.maxValue, 1)
        XCTAssertEqual(slider.doubleValue, 0.6, accuracy: 1e-9)
        XCTAssertTrue(slider.isContinuous)
        XCTAssertNotNil(state as? APSKAppKitSliderState)
    }

    func testASliderIsDrawnByItsCellWithNoHostedSlider() throws {
        let (view, _) = makeSlider(value: 0.6, overrides: SliderOverrides())
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        XCTAssertTrue(slider.cell is APSKAppKitSliderCell)
        // A stock NSSlider on macOS 26 hosts a SwiftUI slider as a subview;
        // the cell-drawn slider has none, before and after it is laid out.
        XCTAssertTrue(slider.subviews.isEmpty)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 40),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = slider
        slider.layoutSubtreeIfNeeded()
        XCTAssertTrue(slider.subviews.isEmpty)
        // Its value, role and height are a stock slider's.
        XCTAssertEqual(slider.doubleValue, 0.6, accuracy: 1e-9)
        XCTAssertEqual(slider.cell?.accessibilityRole(), .slider)
        XCTAssertEqual(APSKAppKitSliderMetrics.height, NSSlider(frame: .zero).intrinsicContentSize.height)
    }

    func testASliderIsReadAsASlider() throws {
        let overrides = SliderOverrides()
        overrides.apskAccessibilityLabel = "Volume"
        overrides.accessibilityIdentifier = "volume"
        let (view, _) = makeSlider(value: 0.5, overrides: overrides)
        XCTAssertEqual((view as? NSControl)?.cell?.accessibilityRole(), .slider)
        XCTAssertEqual(view.accessibilityLabel(), "Volume")
        XCTAssertEqual(view.accessibilityIdentifier(), "volume")
    }

    func testASliderKeepsOneFixedSize() throws {
        let (plain, _) = makeSlider(value: 0.5, overrides: SliderOverrides())
        XCTAssertEqual(plain.intrinsicContentSize,
                       NSSize(width: APSKAppKitSliderMetrics.defaultWidth, height: NSSlider(frame: .zero).intrinsicContentSize.height))
        let sized = SliderOverrides()
        sized.minWidth = 360
        sized.maxWidth = 360
        let (wide, _) = makeSlider(value: 0.5, overrides: sized)
        XCTAssertEqual(wide.intrinsicContentSize.width, 360)
        let slider = try XCTUnwrap(wide as? APSKAppKitSlider)
        slider.doubleValue = 0.9
        slider.valueChanged(nil)
        XCTAssertEqual(wide.intrinsicContentSize.width, 360)
    }

    func testTheWidthRuleMatchesSwiftUIsFrame() {
        XCTAssertEqual(APSKAppKitSliderMetrics.width(minWidth: 280, maxWidth: nil), 280)
        XCTAssertEqual(APSKAppKitSliderMetrics.width(minWidth: 400, maxWidth: 300), 300)
        XCTAssertEqual(APSKAppKitSliderMetrics.width(minWidth: nil, maxWidth: 150), 150)
        XCTAssertEqual(APSKAppKitSliderMetrics.width(minWidth: nil, maxWidth: nil), APSKAppKitSliderMetrics.defaultWidth)
    }

    func testADraggedSliderSendsEachNewValueOnce() throws {
        let (view, _) = makeSlider(value: 0.2, overrides: SliderOverrides(), token: 9)
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        slider.doubleValue = 0.4
        slider.valueChanged(nil)
        slider.valueChanged(nil) // AppKit sends again with the knob still
        slider.doubleValue = 0.7
        slider.valueChanged(nil)
        XCTAssertEqual(FiredValues.list.map(\.0), [9, 9])
        XCTAssertEqual(FiredValues.list.map(\.1), [0.4, 0.7])
    }

    func testASteppedSliderSnapsToItsSteps() throws {
        let overrides = SliderOverrides()
        overrides.step = 10
        let (view, _) = makeSlider(value: 50, minimum: 0, maximum: 100, overrides: overrides, token: 3)
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        slider.doubleValue = 63.7
        slider.valueChanged(nil)
        XCTAssertEqual(slider.doubleValue, 60)
        slider.doubleValue = 66
        slider.valueChanged(nil)
        XCTAssertEqual(FiredValues.list.map(\.1), [60, 70])
    }

    func testVoiceOverAndTheKeyboardMoveACoarseSteppedSliderOneStep() throws {
        // A rating slider: AppKit's own increment (5 % of the range) would
        // snap straight back to the same step.
        let overrides = SliderOverrides()
        overrides.step = 1
        let (view, _) = makeSlider(value: 2, minimum: 0, maximum: 5, overrides: overrides, token: 4)
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        slider.accessibilityPerformIncrement()
        XCTAssertEqual(slider.doubleValue, 3)
        XCTAssertEqual(FiredValues.list.map(\.1), [3])
        slider.accessibilityPerformDecrement()
        XCTAssertEqual(slider.doubleValue, 2)
        XCTAssertEqual(FiredValues.list.map(\.1), [3, 2])
    }

    func testASteppedSliderDrawsATickPerStepWhenTheStepsDivideItsRange() throws {
        let even = SliderOverrides()
        even.step = 25
        let (view, _) = makeSlider(value: 50, minimum: 0, maximum: 100, overrides: even)
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        XCTAssertEqual(slider.numberOfTickMarks, 5)
        XCTAssertTrue(slider.allowsTickMarkValuesOnly)
        XCTAssertEqual(slider.intrinsicContentSize.height, APSKAppKitSliderMetrics.heightWithTickMarks)
        let uneven = SliderOverrides()
        uneven.step = 30
        let (other, _) = makeSlider(value: 60, minimum: 0, maximum: 100, overrides: uneven)
        XCTAssertEqual((other as? APSKAppKitSlider)?.numberOfTickMarks, 0)
        XCTAssertEqual(APSKAppKitSliderMetrics.tickMarks(minimum: 0, maximum: 1, step: 0.001), 0)
    }

    func testAValueCrystalSetsLandsOnAStepInsideTheRange() throws {
        let overrides = SliderOverrides()
        overrides.step = 10
        let (view, state) = makeSlider(value: 50, minimum: 0, maximum: 100, overrides: overrides)
        let carrier = try XCTUnwrap(state as? APSKSliderValueCarrier)
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        carrier.apskSetSliderValueProgrammatically(73)
        XCTAssertEqual(slider.doubleValue, 70)
        carrier.apskSetSliderValueProgrammatically(140)
        XCTAssertEqual(slider.doubleValue, 100)
        XCTAssertTrue(FiredValues.list.isEmpty)
    }

    func testAnInfiniteWidthCountsAsNone() {
        XCTAssertEqual(APSKAppKitSliderMetrics.width(minWidth: nil, maxWidth: .infinity), APSKAppKitSliderMetrics.defaultWidth)
        XCTAssertEqual(APSKAppKitSliderMetrics.width(minWidth: 280, maxWidth: .infinity), 280)
    }

    func testCrystalSettingTheSliderCallsNothingBack() throws {
        let (view, state) = makeSlider(value: 0.1, overrides: SliderOverrides(), token: 5)
        let carrier = try XCTUnwrap(state as? APSKSliderValueCarrier)
        carrier.apskSetSliderValueProgrammatically(0.8)
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        XCTAssertEqual(slider.doubleValue, 0.8, accuracy: 1e-9)
        XCTAssertTrue(FiredValues.list.isEmpty)
        // The person's next move from there reports, its first value too.
        slider.doubleValue = 0.5
        slider.valueChanged(nil)
        XCTAssertEqual(FiredValues.list.map(\.1), [0.5])
    }

    func testATintedSliderFillsItsTrackWithTheTint() throws {
        let overrides = SliderOverrides()
        overrides.foregroundColor = .systemOrange
        let (view, _) = makeSlider(value: 0.75, overrides: overrides)
        XCTAssertEqual((view as? APSKAppKitSlider)?.trackFillColor, .systemOrange)
    }

    /// Row 72: with a brand tint and no tint of its own, the track takes the
    /// brand accent (the stored mount color); with no brand it keeps the
    /// system accent.
    func testABrandTintFillsAnUntintedSlidersTrackWithTheBrandAccent() throws {
        APSKRuntime.clearBrandTint()
        let (plain, _) = makeSlider(value: 0.5, overrides: SliderOverrides())
        XCTAssertNil(try XCTUnwrap(plain as? APSKAppKitSlider).trackFillColor, "no brand: the system accent")
        APSKRuntime.setBrandTint(red: 0.85, green: 0.2, blue: 0.55, alpha: 1)
        let brandAccent = try XCTUnwrap(APSKThemeMountColors.current.controlAccent)
        let (branded, _) = makeSlider(value: 0.5, overrides: SliderOverrides())
        let slider = try XCTUnwrap(branded as? APSKAppKitSlider)
        XCTAssertEqual(slider.trackFillColor, brandAccent, "the brand accent")
    }

    func testASlidersOwnTintWinsOverTheBrandAccent() throws {
        APSKRuntime.setBrandTint(red: 0.85, green: 0.2, blue: 0.55, alpha: 1)
        let overrides = SliderOverrides()
        overrides.foregroundColor = .systemOrange
        let (view, _) = makeSlider(value: 0.5, overrides: overrides)
        XCTAssertEqual(try XCTUnwrap(view as? APSKAppKitSlider).trackFillColor, .systemOrange)
    }

    func testAHiddenSliderKeepsItsSpaceAndTakesNoClicks() throws {
        let overrides = SliderOverrides()
        overrides.hidden = 1
        let (view, _) = makeSlider(value: 0.5, overrides: overrides)
        let slider = try XCTUnwrap(view as? APSKAppKitSlider)
        slider.frame = NSRect(origin: .zero, size: slider.intrinsicContentSize)
        XCTAssertEqual(slider.alphaValue, 0)
        XCTAssertNil(slider.hitTest(NSPoint(x: slider.bounds.midX, y: slider.bounds.midY)))
        XCTAssertTrue(slider.refusesFirstResponder)
    }

    func testASliderWithAnOverrideItCannotDrawKeepsSwiftUI() {
        for set in [{ (o: SliderOverrides) in o.backgroundColor = .red },
                    { (o: SliderOverrides) in o.paddingLeading = 4 },
                    { (o: SliderOverrides) in o.minHeight = 40 }] {
            let overrides = SliderOverrides()
            set(overrides)
            let (view, state) = makeSlider(value: 0.5, overrides: overrides)
            XCTAssertTrue(isHosting(view))
            // The facade's storage answers the same setter.
            XCTAssertNotNil(state as? APSKSliderValueCarrier)
        }
    }
}
#endif
