// AppKitStepper — `UI::Stepper` as a plain AppKit `NSStepper` with its value
// beside it, on macOS. The value rolls like a lock wheel (the catalog's
// stepper): the up arrow rolls the digits up, the down arrow rolls them
// down, and the new digit leans in from the side of the arrow pressed. The
// stepper's `roll_direction` can hold the roll always up or always down.
//
// The value is an `NSTextField` label that keeps the real text for
// VoiceOver and for measuring; the digit roll (`Effects/DigitRoll.swift`)
// draws it. The roll runs on Core Animation's render server, and under
// Reduce Motion the changed digits cross-fade over 100 ms.
//
// The view lays its parts out by frame with one intrinsic size, so a
// stepper adds no constraints of its own. The value field is as wide as
// the widest value the range can show, so the arrows never move.
//
// A stepper with an override the AppKit control cannot draw (background,
// padding, border, shadow, corner radius, frame, a foreground color) keeps
// the SwiftUI facade.

#if os(macOS)
import AppKit
import Foundation

/// The stepper's cell, which holds the value an `APSKValueStepper` shows.
/// A value the app sets waits here as `pendingValue` and becomes the cell's
/// own value the moment anything reads the value: AppKit reads it before it
/// steps (a click, each autorepeat, an arrow key, VoiceOver's increment and
/// decrement) and when VoiceOver asks for it, so a step always starts from
/// the value the app set last.
final class APSKValueStepperCell: NSStepperCell {
    /// The value the app set that the cell does not hold yet.
    private(set) var pendingValue: Double?

    func setPendingValue(_ value: Double) {
        pendingValue = value
    }

    /// Makes the pending value the cell's own.
    func takePendingValue() {
        guard let value = pendingValue else { return }
        pendingValue = nil
        if super.doubleValue != value { super.doubleValue = value }
    }

    override var doubleValue: Double {
        get { takePendingValue(); return super.doubleValue }
        set { pendingValue = nil; super.doubleValue = newValue }
    }

    override var floatValue: Float {
        get { takePendingValue(); return super.floatValue }
        set { pendingValue = nil; super.floatValue = newValue }
    }

    override var intValue: Int32 {
        get { takePendingValue(); return super.intValue }
        set { pendingValue = nil; super.intValue = newValue }
    }

    override var integerValue: Int {
        get { takePendingValue(); return super.integerValue }
        set { pendingValue = nil; super.integerValue = newValue }
    }

    override var objectValue: Any? {
        get { takePendingValue(); return super.objectValue }
        set { pendingValue = nil; super.objectValue = newValue }
    }

    override var stringValue: String {
        get { takePendingValue(); return super.stringValue }
        set { pendingValue = nil; super.stringValue = newValue }
    }
}

/// `NSStepper` that tells VoiceOver its value as the text beside it shows
/// it (with its decimals), read when VoiceOver asks. Setting the stepper's
/// accessibility value on every change cost a row of steppers more main-thread
/// time than rolling their digits.
///
/// A value the app sets waits in the cell (`APSKValueStepperCell`) and
/// reaches the control only when the control's own value matters: when
/// anything reads it, before a person uses the control (a click, a key, a
/// scroll, VoiceOver's increment and decrement) and before it takes focus.
/// On macOS 27 setting `doubleValue` updates the control's SwiftUI graph and
/// lays it out again: a row of 23 steppers that Crystal sets on every tap
/// spent about 5.5 ms of the tap there (m4-mini-02, 2026-11-30), for a
/// control that draws the same arrows at any value.
final class APSKValueStepper: NSStepper {
    override class var cellClass: AnyClass? {
        get { APSKValueStepperCell.self }
        set {}
    }

    /// The value as shown, for VoiceOver.
    var valueText: String?

    private var valueCell: APSKValueStepperCell? { cell as? APSKValueStepperCell }

    /// The value the app set that the control does not hold yet.
    var pendingValue: Double? { valueCell?.pendingValue }

    /// Sets the value the app wants shown. The control takes it when its
    /// value next matters (see the type's comment).
    func setValueFromApp(_ value: Double) {
        if let valueCell {
            valueCell.setPendingValue(value)
        } else if super.doubleValue != value {
            super.doubleValue = value
        }
    }

    /// Hands the pending value to the control.
    func takePendingValue() {
        valueCell?.takePendingValue()
    }

    override var doubleValue: Double {
        get { takePendingValue(); return super.doubleValue }
        set { super.doubleValue = newValue }
    }

    override var intValue: Int32 {
        get { takePendingValue(); return super.intValue }
        set { super.intValue = newValue }
    }

    override var objectValue: Any? {
        get { takePendingValue(); return super.objectValue }
        set { super.objectValue = newValue }
    }

    override func mouseDown(with event: NSEvent) {
        takePendingValue()
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        takePendingValue()
        super.keyDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        takePendingValue()
        super.scrollWheel(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        takePendingValue()
        return super.becomeFirstResponder()
    }

    override func accessibilityPerformIncrement() -> Bool {
        takePendingValue()
        return super.accessibilityPerformIncrement()
    }

    override func accessibilityPerformDecrement() -> Bool {
        takePendingValue()
        return super.accessibilityPerformDecrement()
    }

    override func accessibilityValue() -> Any? {
        valueText ?? super.accessibilityValue()
    }
}


final class APSKAppKitStepperView: NSView {
    static let spacing: CGFloat = 8
    /// The value's font, made once for every stepper (a list mounts one
    /// stepper per row).
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)

    let stepper = APSKValueStepper(frame: .zero)
    let valueField = NSTextField(labelWithString: "")
    let label: NSTextField?
    let roll: APSKDigitRollEffect
    let decimals: Int
    var actionToken: UInt64 = 0
    private var shownValue: Double

    init(label: String, value: Double, minimum: Double, maximum: Double, step: Double, wraps: Bool,
         direction: APSKDigitRollDirection) {
        self.label = label.isEmpty ? nil : NSTextField(labelWithString: label)
        self.decimals = APSKAppKitStepperView.decimals(of: step)
        self.roll = APSKDigitRollEffect(direction: direction)
        self.shownValue = value
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        stepper.minValue = minimum
        stepper.maxValue = maximum
        stepper.increment = step
        stepper.valueWraps = wraps
        stepper.autorepeat = true
        stepper.doubleValue = value
        stepper.target = self
        stepper.action = #selector(stepped(_:))
        stepper.translatesAutoresizingMaskIntoConstraints = true
        valueField.font = Self.valueFont
        valueField.alignment = .center
        valueField.stringValue = format(value)
        valueField.translatesAutoresizingMaskIntoConstraints = true
        // The stepper names itself; VoiceOver reads its value from the
        // stepper, not from the label beside it.
        valueField.setAccessibilityElement(false)
        if let field = self.label {
            field.setAccessibilityElement(false)
            addSubview(field)
        }
        addSubview(valueField)
        addSubview(stepper)
        setAccessibilityElement(false)
        if let layer = APSKAppKitStepperView.layer(of: valueField) {
            APSKEffectHost.attach(roll, named: APSKDigitRollEffect.effectName, to: layer)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    private static func layer(of view: NSView) -> CALayer? {
        view.wantsLayer = true
        return view.layer
    }

    /// The decimal places a step needs: 0 for whole steps, up to 3.
    static func decimals(of step: Double) -> Int {
        var places = 0
        var scaled = step
        while places < 3, abs(scaled.rounded() - scaled) > 1e-9 {
            places += 1
            scaled *= 10
        }
        return places
    }

    func format(_ value: Double) -> String {
        decimals == 0 ? String(Int(value.rounded())) : String(format: "%.\(decimals)f", value)
    }

    /// The stepper's own size. On macOS 26 `NSStepper` answers
    /// `intrinsicContentSize` through a SwiftUI view graph, about half a
    /// millisecond a call, and the row asks on every sizing and layout pass:
    /// a screen of steppers spent most of its first mount there. The size
    /// depends only on the control size, so it is asked once per control
    /// size for the whole app (main thread only, as all AppKit).
    private lazy var stepperSize: NSSize = Self.stepperSize(for: stepper)

    private static var stepperSizes: [NSControl.ControlSize: NSSize] = [:]

    private static func stepperSize(for stepper: NSStepper) -> NSSize {
        if let known = stepperSizes[stepper.controlSize] { return known }
        let measured = stepper.intrinsicContentSize
        stepperSizes[stepper.controlSize] = measured
        return measured
    }

    /// The value's width, measured once: the minimum, maximum and font are
    /// set in `init` and never change.
    private lazy var valueWidth: CGFloat = measureValueWidth()

    private func measureValueWidth() -> CGFloat {
        let font = valueField.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let widest = [stepper.minValue, stepper.maxValue].map { format($0) }.max { $0.count < $1.count } ?? ""
        let sample = String(repeating: "0", count: widest.count)
        let size = (sample as NSString).size(withAttributes: [.font: font])
        return ceil(size.width) + 8
    }

    private var rowSize: NSSize {
        let valueHeight = valueField.intrinsicContentSize.height
        var width = valueWidth + Self.spacing + stepperSize.width
        var height = max(stepperSize.height, valueHeight)
        if let field = label {
            let size = field.intrinsicContentSize
            width += ceil(size.width) + Self.spacing
            height = max(height, size.height)
        }
        return NSSize(width: width, height: height)
    }

    override var intrinsicContentSize: NSSize { rowSize }

    override func layout() {
        super.layout()
        let row = rowSize
        var x: CGFloat = 0
        if let field = label {
            let size = field.intrinsicContentSize
            field.frame = NSRect(x: 0, y: (row.height - size.height) / 2, width: ceil(size.width), height: size.height)
            x = ceil(size.width) + Self.spacing
        }
        let valueHeight = valueField.intrinsicContentSize.height
        valueField.frame = NSRect(x: x, y: (row.height - valueHeight) / 2, width: valueWidth, height: valueHeight)
        x += valueWidth + Self.spacing
        stepper.frame = NSRect(x: x, y: (row.height - stepperSize.height) / 2, width: stepperSize.width, height: stepperSize.height)
    }

    /// The person pressed an arrow. The roll follows the arrow: up rolls
    /// up, even when the value wrapped from the maximum to the minimum.
    @objc func stepped(_ sender: Any?) {
        let newValue = stepper.doubleValue
        guard newValue != shownValue else { return }
        // The arrow pressed sets the roll. The event says which one when it can
        // (the click's half of the stepper, or the arrow key); otherwise the
        // values do: a step that lands below the old value is minus, unless the
        // stepper wraps and plus would have passed the maximum.
        let pressedUp = pressedArrowIsUp(NSApp.currentEvent) ?? valuesSayUp(from: shownValue, to: newValue)
        roll.prepareNextRoll(changeGoesUp: pressedUp, side: pressedUp ? 1 : -1)
        show(newValue)
        CallbackBridge.fire(token: actionToken, value: newValue)
    }

    /// True for the up arrow, false for the down arrow, nil when `event`
    /// is not a click on the stepper or an arrow key.
    func pressedArrowIsUp(_ event: NSEvent?) -> Bool? {
        guard let event else { return nil }
        switch event.type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            guard event.window === stepper.window else { return nil }
            let point = stepper.convert(event.locationInWindow, from: nil)
            guard stepper.bounds.contains(point) else { return nil }
            let upperHalf = stepper.isFlipped ? point.y < stepper.bounds.midY : point.y > stepper.bounds.midY
            return upperHalf
        case .keyDown:
            switch event.specialKey {
            case .upArrow?: return true
            case .downArrow?: return false
            default: return nil
            }
        default:
            return nil
        }
    }

    /// Which arrow a change from `old` to `new` came from, read from the
    /// values alone: one step up or down is plus or minus; any other change
    /// is a wrap, which goes the other way. (On a range of two values a wrap
    /// and a step look the same; the event decides those.)
    func valuesSayUp(from old: Double, to new: Double) -> Bool {
        // Without wrapping a value only moves the way its arrow points (a
        // step that clamps at the limit included).
        guard stepper.valueWraps else { return new > old }
        let tolerance = stepper.increment * 1e-6
        if abs(new - (old + stepper.increment)) <= tolerance { return true }
        if abs(new - (old - stepper.increment)) <= tolerance { return false }
        return new < old
    }

    /// Shows `value`: Crystal set it, or the person stepped to it.
    func show(_ value: Double) {
        shownValue = value
        stepper.setValueFromApp(value)
        let text = format(value)
        stepper.valueText = text
        guard valueField.stringValue != text else {
            roll.clearPendingRoll()
            return
        }
        valueField.stringValue = text
        valueField.apskDigitRollTextDidChange()
    }

    /// SwiftUI's `.hidden()`: the stepper keeps its space, but is not drawn
    /// and takes no clicks and no keyboard focus.
    var keepsSpaceWhileHidden = false {
        didSet {
            alphaValue = keepsSpaceWhileHidden ? 0 : 1
            stepper.refusesFirstResponder = keepsSpaceWhileHidden
            stepper.setAccessibilityElement(!keepsSpaceWhileHidden)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        keepsSpaceWhileHidden ? nil : super.hitTest(point)
    }
}

enum APSKAppKitStepperFactory {
    static func supports(_ overrides: StepperOverrides) -> Bool {
        overrides.foregroundColor == nil
            && overrides.backgroundColor == nil && overrides.cornerRadius == nil
            && overrides.paddingTop == nil && overrides.paddingLeading == nil
            && overrides.paddingBottom == nil && overrides.paddingTrailing == nil
            && overrides.borderWidth == nil && overrides.borderColor == nil
            && overrides.shadowRadius == nil && overrides.shadowColor == nil
            && overrides.shadowOffsetX == nil && overrides.shadowOffsetY == nil
            && overrides.minWidth == nil && overrides.minHeight == nil
            && overrides.maxWidth == nil && overrides.maxHeight == nil
    }

    static func make(label: String, value: Double, minimum: Double, maximum: Double,
                     overrides: StepperOverrides, actionToken: UInt64) -> APSKAppKitStepperView {
        let direction = overrides.rollDirection.flatMap { APSKDigitRollDirection(rawValue: $0.int32Value) } ?? .followChange
        let view = APSKAppKitStepperView(
            label: label, value: value, minimum: minimum, maximum: maximum,
            step: overrides.step?.doubleValue ?? 1, wraps: overrides.wraps?.boolValue ?? false,
            direction: direction)
        view.actionToken = actionToken
        let name = overrides.apskAccessibilityLabel ?? label
        if !name.isEmpty { view.stepper.setAccessibilityLabel(name) }
        view.stepper.valueText = view.format(value)
        if let identifier = overrides.accessibilityIdentifier { view.stepper.setAccessibilityIdentifier(identifier) }
        if let opacity = overrides.opacity { view.alphaValue = CGFloat(opacity.doubleValue) }
        if let hidden = overrides.hidden, hidden.boolValue { view.keepsSpaceWhileHidden = true }
        return view
    }
}

/// Builds a `UI::Stepper`: an AppKit `NSStepper` with its rolling value when
/// it draws every override the stepper sets, else the SwiftUI facade.
/// Returns a +1 retained view (the Crystal handle releases it).
@_cdecl("apsk_make_appkit_stepper")
public func apskMakeAppKitStepper(
    _ cLabel: UnsafePointer<CChar>?,
    _ value: Double,
    _ minimum: Double,
    _ maximum: Double,
    _ overridesPointer: UnsafeMutableRawPointer,
    _ actionToken: UInt64
) -> UnsafeMutableRawPointer {
    let label = cLabel.map { String(cString: $0) } ?? ""
    let overrides = Unmanaged<StepperOverrides>.fromOpaque(overridesPointer).takeUnretainedValue()
    guard APSKAppKitStepperFactory.supports(overrides) else {
        let hosted = StepperFacade.makeStepper(label: label, value: value, minimum: minimum, maximum: maximum,
                                               overrides: overrides, actionToken: actionToken)
        return Unmanaged.passRetained(hosted).toOpaque()
    }
    let view = APSKAppKitStepperFactory.make(label: label, value: value, minimum: minimum, maximum: maximum,
                                             overrides: overrides, actionToken: actionToken)
    return Unmanaged.passRetained(view).toOpaque()
}

/// Sets a rendered AppKit stepper's value without calling Crystal; the
/// digits roll the way the value moved. Does nothing for a SwiftUI stepper.
/// Main thread only.
@_cdecl("apsk_appkit_stepper_set_value")
public func apskAppKitStepperSetValue(_ viewPointer: UnsafeMutableRawPointer, _ value: Double) {
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    (view as? APSKAppKitStepperView)?.show(value)
}

/// The text a rendered AppKit stepper shows now (specs and probes), written
/// into `buffer` as UTF-8 with a terminating NUL; returns its byte length,
/// or -1 for a SwiftUI stepper.
@_cdecl("apsk_appkit_stepper_shown_text")
public func apskAppKitStepperShownText(_ viewPointer: UnsafeMutableRawPointer, _ buffer: UnsafeMutablePointer<CChar>, _ capacity: Int32) -> Int32 {
    let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
    guard let stepper = view as? APSKAppKitStepperView else { return -1 }
    let bytes = Array(stepper.valueField.stringValue.utf8.prefix(Int(capacity) - 1))
    for (index, byte) in bytes.enumerated() { buffer[index] = CChar(bitPattern: byte) }
    buffer[bytes.count] = 0
    return Int32(bytes.count)
}
#endif
