// AppKitSlider — `UI::Slider` as a plain AppKit `NSSlider` on macOS.
//
// With a SwiftUI `Slider` in an `NSHostingView` per row, the 40-row lane
// screen's first mount took 137 to 161 ms on m4-mini-01 against 56 to 60 ms
// for the press row's plain AppKit controls (C1's first_mount A/B, row 72);
// an `NSSlider` is built, laid out and drawn by AppKit alone. AppKit draws the knob's pressed,
// hover and focus looks itself, in the first frame of the press.
//
// The slider's cell draws it. On macOS 26 a stock `NSSlider` hosts a
// SwiftUI slider of its own inside (an `_NSCoreHostingView` with a lift
// portal for the knob), built in `init` and laid out in the first
// layout: about 0.7 ms to build, 0.6 ms to lay out and 0.3 ms to draw per
// slider on m4-mini-01, so the 40-row screen's sliders cost about 45 ms
// of its first mount (the row 72 effect row crossed its 102 ms limit).
// AppKit keeps a slider on its cell when the cell draws its own knob, so
// `APSKAppKitSliderCell` overrides `drawKnob(_:)` and calls AppKit's own:
// the same CoreUI track, knob, tick marks, track fill, focus ring and
// pressed look, with no hosting view (`APSKCellDrawnSlider`).
//
// The slider keeps one fixed size, chosen once: its width is the view's
// `minimum_width` (capped by `maximum_width`), else `maximum_width`, else
// `defaultWidth`; its height is AppKit's own for the control size. A value
// change never measures or lays anything out again.
//
// Every change while dragging reaches Crystal's `on_change` once per new
// value, as the SwiftUI facade's `.onChange` did; a value Crystal sets
// (`apsk_slider_set_value`) moves the knob without calling back. A `step`
// snaps the value to the steps from `minimum` and draws a tick per step
// when the steps divide the range, as SwiftUI's stepped slider does; the
// arrow keys and VoiceOver's increment move one step.
//
// The slider covers a tint (the track fill: the view's `tint_color`, else
// the brand accent, as `ControlAccent` orders them), the
// width overrides, hidden, opacity and the accessibility identifier and
// label. Any other override (a background, corner radius, padding,
// border, shadow or height) keeps the SwiftUI facade.

#if os(macOS)
import AppKit
import Foundation

enum APSKAppKitSliderMetrics {
    /// The width of a slider whose view sets none (the expressive slider's
    /// default width too).
    static let defaultWidth: CGFloat = 200
    /// AppKit's own height for a regular horizontal slider, measured once
    /// on a cell-drawn slider (the same height as a stock `NSSlider`,
    /// without building the stock slider's SwiftUI host to measure it).
    static let height: CGFloat = APSKCellDrawnSlider(frame: .zero).intrinsicContentSize.height
    /// The same with tick marks below the track, measured once.
    static let heightWithTickMarks: CGFloat = {
        let slider = APSKCellDrawnSlider(frame: .zero)
        slider.numberOfTickMarks = 2
        return slider.intrinsicContentSize.height
    }()
    /// The most tick marks a stepped slider draws; a finer step snaps
    /// without them.
    static let maximumTickMarks = 101

    /// The tick marks a slider with *step* draws: one per step when the
    /// steps divide the range evenly (as SwiftUI's stepped slider draws
    /// them), else 0.
    static func tickMarks(minimum: Double, maximum: Double, step: Double) -> Int {
        guard step > 0, maximum > minimum else { return 0 }
        let steps = (maximum - minimum) / step
        let whole = steps.rounded()
        guard abs(steps - whole) < 1e-9, whole >= 1, whole < Double(maximumTickMarks) else { return 0 }
        return Int(whole) + 1
    }

    /// The width a slider keeps: `minWidth` capped by `maxWidth`, else
    /// `maxWidth`, else `defaultWidth`. An infinite width (SwiftUI's
    /// `.infinity`) counts as none.
    static func width(minWidth: CGFloat?, maxWidth: CGFloat?) -> CGFloat {
        let least = minWidth.flatMap { $0.isFinite ? $0 : nil }
        let most = maxWidth.flatMap { $0.isFinite ? $0 : nil }
        if let least {
            guard let most else { return least }
            return min(least, most)
        }
        return most ?? defaultWidth
    }
}

/// Use the native drawing with a pressed size or opacity. Overriding
/// `drawKnob(_:)` is what keeps AppKit drawing the slider through its
/// cell instead of the SwiftUI slider a stock `NSSlider` hosts on
/// macOS 26 (see the header).
final class APSKAppKitSliderCell: NSSliderCell {
    private let theme = NativeTheme.current

    override func drawBar(inside rect: NSRect, flipped: Bool) {
        guard let theme, let slider = controlView as? NSSlider, !slider.isVertical else {
            super.drawBar(inside: rect, flipped: flipped)
            return
        }
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        (slider is BrandSlider ? ComponentStyle.color("rail") : theme.platform(\.line)).setFill()
        path.fill()
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        (slider.trackFillColor ?? theme.platform(\.ink)).setFill()
        let knob = knobRect(flipped: flipped)
        let rtl = slider.userInterfaceLayoutDirection == .rightToLeft
        NSRect(x: rtl ? knob.midX : rect.minX, y: rect.minY,
               width: rtl ? rect.maxX - knob.midX : knob.midX - rect.minX, height: rect.height).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func drawKnob(_ knobRect: NSRect) {
        if let slider = controlView as? BrandSlider, let glyph = slider.glyph {
            let side: CGFloat = slider.isHighlighted && !ComponentStyle.reduced ? 30 : 26
            let box = NSRect(x: knobRect.midX-side/2, y: knobRect.midY-side/2, width: side, height: side)
            if glyph == "crystal" {
                ComponentStyle.resource("knob")?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else if let context = ComponentStyle.context {
                ComponentStyle.drawGlyph(glyph, in: box, tint: ComponentStyle.color("link"), context: context)
            }
            return
        }
        guard let slider = controlView as? APSKAppKitSlider else {
            super.drawKnob(knobRect)
            return
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.cgContext.setAlpha(slider.knobAlpha)
        super.drawKnob(slider.knobFrame(knobRect))
    }
}

/// An `NSSlider` its cell draws (`APSKAppKitSliderCell`).
class APSKCellDrawnSlider: NSSlider {
    override class var cellClass: AnyClass? {
        get { APSKAppKitSliderCell.self }
        set { _ = newValue }
    }
}

/// The `NSSlider` a slider mounts as, with its fixed size, the value it
/// last reported, and the change it reports to Crystal.
final class APSKAppKitSlider: APSKCellDrawnSlider {
    // Animating the cell's drawing leaves its hit target and value untouched.
    // Keep the two endpoints interruptible during a quick press and release.
    private var feedbackTimer: Timer?
    private(set) var feedbackAmount: CGFloat = 0 {
        didSet { needsDisplay = true }
    }
    private var fadesKnob = false
    var knobAlpha: CGFloat { fadesKnob ? 1 - 0.2 * feedbackAmount : 1 }

    func knobFrame(_ rect: NSRect) -> NSRect {
        let growth = fadesKnob ? 0 : min(rect.width, rect.height) * 0.05 * feedbackAmount
        return rect.insetBy(dx: -growth, dy: -growth)
    }

    func setHeld(_ held: Bool, reduced: Bool, clock: @escaping () -> CFTimeInterval = CACurrentMediaTime) {
        feedbackTimer?.invalidate()
        fadesKnob = reduced
        let initial = feedbackAmount
        let target: CGFloat = held ? 1 : 0
        let duration = reduced ? AssetPipelineMotion.durationReducedMotion : AssetPipelineMotion.durationInstant
        let start = clock()
        let rate = max(60, window?.screen?.maximumFramesPerSecond ?? 60)
        // NSSlider tracks the mouse in its own run-loop mode. A timer in
        // the default mode would miss the entire press.
        let timer = Timer(timeInterval: 1 / Double(rate), repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let fraction = min(1, (clock() - start) / duration)
                let amount: Double
                if #available(macOS 14, *) {
                    amount = AssetPipelineMotion.easeOut.unitCurve.value(at: fraction)
                } else {
                    amount = fraction
                }
                self.feedbackAmount = initial + (target - initial) * amount
                if fraction >= 1 { timer.invalidate() }
            }
        }
        feedbackTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        setHeld(true, reduced: reduced)
        defer { setHeld(false, reduced: reduced) }
        super.mouseDown(with: event)
    }

    let fixedSize: NSSize
    var actionToken: UInt64 = 0
    /// 0 for a continuous slider.
    let step: Double
    /// The value Crystal set last, or the last value reported to Crystal.
    private(set) var reportedValue: Double

    init(value: Double, minimum: Double, maximum: Double, step: Double, width: CGFloat) {
        let tickMarks = APSKAppKitSliderMetrics.tickMarks(minimum: minimum, maximum: maximum, step: step)
        let height = tickMarks > 0 ? APSKAppKitSliderMetrics.heightWithTickMarks : APSKAppKitSliderMetrics.height
        self.fixedSize = NSSize(width: width, height: height)
        self.step = step
        self.reportedValue = value
        super.init(frame: NSRect(origin: .zero, size: fixedSize))
        minValue = minimum
        maxValue = maximum
        if step > 0 {
            // The arrow keys and VoiceOver's increment move one step;
            // AppKit's own increment is 5 % of the range, which a coarser
            // step would snap straight back from.
            altIncrementValue = step
        }
        if tickMarks > 0 {
            // As SwiftUI's stepped slider: a tick per step, and the knob
            // stops only on them.
            numberOfTickMarks = tickMarks
            allowsTickMarkValuesOnly = true
        }
        doubleValue = value
        isContinuous = true
        target = self
        action = #selector(valueChanged(_:))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var intrinsicContentSize: NSSize { fixedSize }

    /// *value* on the slider's steps (from `minValue`) and inside its range.
    func snapped(_ value: Double) -> Double {
        var result = value
        if step > 0 {
            result = minValue + ((value - minValue) / step).rounded() * step
        }
        return min(max(result, minValue), maxValue)
    }

    /// Sets the shown value without calling Crystal (Crystal set it), on a
    /// step and inside the range, as the slider shows it.
    func setValueProgrammatically(_ newValue: Double) {
        let shown = snapped(newValue)
        reportedValue = shown
        if doubleValue != shown { doubleValue = shown }
    }

    /// The person moved the knob: report each new value once.
    @objc func valueChanged(_ sender: Any?) {
        let newValue = snapped(doubleValue)
        if newValue != doubleValue { doubleValue = newValue }
        guard newValue != reportedValue else { return }
        reportedValue = newValue
        CallbackBridge.fire(token: actionToken, value: newValue)
    }

    /// SwiftUI's `.hidden()`: the slider keeps its space, but is not drawn
    /// and takes no clicks and no keyboard focus.
    var keepsSpaceWhileHidden = false {
        didSet {
            alphaValue = keepsSpaceWhileHidden ? 0 : 1
            refusesFirstResponder = keepsSpaceWhileHidden
            setAccessibilityElement(!keepsSpaceWhileHidden)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        keepsSpaceWhileHidden ? nil : super.hitTest(point)
    }
}

/// The AppKit slider's reactive state: the value setter Crystal's
/// `apsk_slider_set_value` calls.
@objc(APSKAppKitSliderState)
public final class APSKAppKitSliderState: NSObject, APSKSliderValueCarrier {
    weak var slider: APSKAppKitSlider?

    public func apskSetSliderValueProgrammatically(_ value: Double) {
        slider?.setValueProgrammatically(value)
    }
}

enum APSKAppKitSliderFactory {
    static func supports(_ overrides: SliderOverrides) -> Bool {
        overrides.knobIcon == nil && overrides.backgroundColor == nil && overrides.cornerRadius == nil
            && overrides.paddingTop == nil && overrides.paddingLeading == nil
            && overrides.paddingBottom == nil && overrides.paddingTrailing == nil
            && overrides.borderWidth == nil && overrides.borderColor == nil
            && overrides.shadowRadius == nil && overrides.shadowColor == nil
            && overrides.shadowOffsetX == nil && overrides.shadowOffsetY == nil
            && overrides.minHeight == nil && overrides.maxHeight == nil
    }

    static func make(value: Double, minimum: Double, maximum: Double, overrides: SliderOverrides,
                     actionToken: UInt64) -> (APSKAppKitSlider, APSKAppKitSliderState) {
        let width = APSKAppKitSliderMetrics.width(minWidth: overrides.minWidth.map { CGFloat($0.doubleValue) },
                                                  maxWidth: overrides.maxWidth.map { CGFloat($0.doubleValue) })
        let step = overrides.step?.doubleValue ?? 0
        let slider = APSKAppKitSlider(value: value, minimum: minimum, maximum: maximum,
                                      step: step > 0 ? step : 0, width: width)
        slider.actionToken = actionToken
        // The filled part of the track takes the control accent, as the
        // SwiftUI slider's `.apskControlAccent` did: the view's tint_color,
        // else the brand accent, else none (the system accent).
        if let accent = ControlAccent.color(explicit: overrides.foregroundColor) { slider.trackFillColor = accent }
        if let name = overrides.apskAccessibilityLabel { slider.setAccessibilityLabel(name) }
        if let identifier = overrides.accessibilityIdentifier { slider.setAccessibilityIdentifier(identifier) }
        if let opacity = overrides.opacity { slider.alphaValue = CGFloat(opacity.doubleValue) }
        if let hidden = overrides.hidden, hidden.boolValue { slider.keepsSpaceWhileHidden = true }
        let state = APSKAppKitSliderState()
        state.slider = slider
        return (slider, state)
    }
}

/// Builds a `UI::Slider`: an AppKit `NSSlider` when it draws every
/// override the slider sets, else the SwiftUI facade. Writes a +1 retained
/// state through `outState` and returns a +1 retained view.
@_cdecl("apsk_make_appkit_slider")
public func apskMakeAppKitSlider(
    _ value: Double,
    _ minimum: Double,
    _ maximum: Double,
    _ overridesPointer: UnsafeMutableRawPointer,
    _ actionToken: UInt64,
    _ outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> UnsafeMutableRawPointer {
    let overrides = Unmanaged<SliderOverrides>.fromOpaque(overridesPointer).takeUnretainedValue()
    guard APSKAppKitSliderFactory.supports(overrides) else {
        let hosted = SliderFacade.makeReactiveSlider(value: value, minimum: minimum, maximum: maximum,
                                                     overrides: overrides, actionToken: actionToken, outState: outState)
        return Unmanaged.passRetained(hosted).toOpaque()
    }
    let (slider, state) = APSKAppKitSliderFactory.make(value: value, minimum: minimum, maximum: maximum,
                                                       overrides: overrides, actionToken: actionToken)
    outState?.pointee = Unmanaged.passRetained(state).toOpaque()
    return Unmanaged.passRetained(slider).toOpaque()
}
#endif
