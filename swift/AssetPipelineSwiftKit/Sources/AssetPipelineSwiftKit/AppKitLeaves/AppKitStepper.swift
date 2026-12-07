// AppKitStepper — `UI::Stepper` as a plain AppKit `NSStepper` with its value
// beside it, on macOS. The value rolls like a lock wheel (the catalog's
// stepper): the up arrow rolls the digits up, the down arrow rolls them
// down, and the new digit leans in from the side of the arrow pressed. The
// stepper's `roll_direction` can hold the roll always up or always down.
//
// The value is a view that keeps the text and draws none of it
// (`APSKStepperValueView`); the digit roll (`Effects/DigitRoll.swift`) draws
// it, and VoiceOver reads the value from the stepper. The roll runs on
// Core Animation's render server, and under Reduce Motion the changed
// digits cross-fade over 100 ms.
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

    /// Called after the control gives up keyboard focus.
    var didResignFocus: (() -> Void)?

    #if DEBUG
    /// Layout passes the control has taken (tests).
    private(set) var layoutPasses = 0

    override func layout() {
        layoutPasses &+= 1
        super.layout()
    }
    #endif

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { didResignFocus?() }
        return resigned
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

/// The stepper's value: a layer the digit roll draws its characters in,
/// with the text kept for the roll, specs and probes. It draws no text of
/// its own while the roll is attached. An `NSTextField` here drew the same
/// text in a clear color under the roll, and each new value invalidated its
/// intrinsic size, so every tap redrew each stepper's field and laid its row
/// out again, `NSStepper` and its SwiftUI graph included. VoiceOver reads
/// the value from the stepper.
final class APSKStepperValueView: NSView, APSKDigitRollTextHost {
    /// The label field this view stands in for: its height and its title
    /// rectangle, so the roll sits where the field drew its text. Measured
    /// once for the app (main thread only, as all AppKit).
    private static let prototype: NSTextField = {
        let field = NSTextField(labelWithString: "0")
        field.font = APSKAppKitStepperView.valueFont
        field.alignment = .center
        return field
    }()

    /// The height the value's line of text takes.
    static let lineHeight: CGFloat = prototype.intrinsicContentSize.height

    /// The text shown. Setting a new text rolls the characters that changed.
    var stringValue: String {
        didSet {
            guard stringValue != oldValue else { return }
            if drawsOwnText { needsDisplay = true }
            notifyHandlers()
        }
    }

    let font: NSFont

    private var handlers: [UUID: () -> Void] = [:]
    private var style: APSKDigitRollTextStyle?

    init(text: String, font: NSFont) {
        self.stringValue = text
        self.font = font
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// True when no roll is attached: the view then draws its text itself.
    private var drawsOwnText = true {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { !drawsOwnText }
    override func updateLayer() {}

    override func draw(_ dirtyRect: NSRect) {
        guard drawsOwnText else { return }
        Self.prototype.cell?.title = stringValue
        Self.prototype.cell?.drawInterior(withFrame: bounds, in: self)
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.lineHeight)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changes = newSize != frame.size
        super.setFrameSize(newSize)
        if changes {
            style = nil
            notifyHandlers()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        style = nil
        notifyHandlers()
    }

    private func notifyHandlers() {
        for handler in handlers.values { handler() }
    }

    // MARK: - APSKDigitRollTextHost

    var digitRollText: String { stringValue }

    func digitRollTextStyle() -> APSKDigitRollTextStyle {
        if let style { return style }
        var color = CGColor(gray: 0, alpha: 1)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            color = NSColor.labelColor.cgColor
        }
        let textRect = Self.prototype.cell?.titleRect(forBounds: bounds) ?? bounds
        let built = APSKDigitRollTextStyle(font: font as CTFont, color: color, textRect: textRect, alignment: .center)
        style = built
        return built
    }

    func digitRollShowsOwnText(_ shows: Bool) {
        drawsOwnText = shows
    }

    func digitRollObserveChanges(_ handler: @escaping () -> Void) -> AnyObject {
        let key = UUID()
        handlers[key] = handler
        return APSKDigitRollObservationToken { [weak self] in
            self?.handlers[key] = nil
        }
    }
}

/// What an idle stepper's picture depends on. The arrows look the same at
/// every value, so one picture serves every stepper in the app that shares
/// these.
struct APSKStepperFaceKey: Hashable {
    let appearance: String
    let scale: CGFloat
    let controlSize: UInt
    let enabled: Bool
    let windowState: Int
    let increaseContrast: Bool
    let reduceTransparency: Bool
    /// -1 at a non-wrapping stepper's minimum, 1 at its maximum, else 0, in
    /// case the control draws an arrow differently at a limit.
    let limit: Int
}

/// An idle stepper: a picture of a real `NSStepper` taken in the same
/// window, at the same size, backing scale, appearance and window state,
/// shown as a layer's contents. It stands in for the control until a person
/// reaches for it. On macOS 27 `NSStepper` draws through a private SwiftUI
/// host that lays itself out again inside the window's layout pass; a row of
/// 40 steppers spent most of a tap's layout there (row 78, m4-mini-02,
/// 2026-12-06). The live control joins the window when the pointer arrives,
/// at a click, a key, a scroll or keyboard focus, and leaves once the pointer
/// has gone and it no longer has focus.
///
/// VoiceOver finds this view as the stepper while it stands in: an
/// incrementor with the stepper's name and value text, whose increment and
/// decrement step the value as the control would.
final class APSKStepperFace: NSView {
    /// Weak: an accessibility client can hold this element after its
    /// stepper view is gone.
    weak var owner: APSKAppKitStepperView?

    init(owner: APSKAppKitStepperView) {
        self.owner = owner
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}

    func show(_ image: CGImage?, scale: CGFloat) {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contentsScale = scale
        layer.contentsGravity = .resize
        layer.contents = image
        CATransaction.commit()
    }

    // MARK: - A person reaches for it

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        owner?.stepper.acceptsFirstMouse(for: event) ?? false
    }

    override func mouseDown(with event: NSEvent) {
        guard let owner else { return }
        owner.engageLiveStepper()
        owner.stepper.mouseDown(with: event)
        owner.releaseLiveStepperWhenIdle()
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let owner else { return super.rightMouseDown(with: event) }
        owner.engageLiveStepper()
        owner.stepper.rightMouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let owner else { return super.scrollWheel(with: event) }
        owner.engageLiveStepper()
        owner.stepper.scrollWheel(with: event)
    }

    override var acceptsFirstResponder: Bool {
        guard let owner else { return false }
        return !owner.keepsSpaceWhileHidden && owner.stepper.acceptsFirstResponder
    }

    /// Keyboard focus passes straight to the live control, on the next turn
    /// of the run loop (any mode, a modal panel's included).
    /// The picture stays shown until the live control has focus: hiding the
    /// first responder would make the window take focus itself.
    override func becomeFirstResponder() -> Bool {
        owner?.engageLiveStepper(hidingFace: false)
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            guard let self, let owner = self.owner else { return }
            if let window = owner.window, window.firstResponder === self {
                window.makeFirstResponder(owner.stepper)
            }
            if owner.isLive { self.isHidden = true }
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard let owner else { return super.keyDown(with: event) }
        owner.engageLiveStepper()
        window?.makeFirstResponder(owner.stepper)
        owner.stepper.keyDown(with: event)
    }

    // MARK: - VoiceOver

    override func isAccessibilityElement() -> Bool {
        guard let owner else { return false }
        return !isHidden && !owner.keepsSpaceWhileHidden
    }
    override func accessibilityRole() -> NSAccessibility.Role? { .incrementor }
    override func accessibilityRoleDescription() -> String? { owner?.stepper.accessibilityRoleDescription() }
    override func accessibilityLabel() -> String? { owner?.stepper.accessibilityLabel() }
    override func accessibilityIdentifier() -> String { owner?.stepper.accessibilityIdentifier() ?? "" }
    override func accessibilityValue() -> Any? {
        guard let owner else { return nil }
        return owner.stepper.valueText ?? owner.format(owner.stepper.doubleValue)
    }
    override func isAccessibilityEnabled() -> Bool { owner?.stepper.isEnabled ?? false }

    override func accessibilityPerformIncrement() -> Bool {
        owner?.stepFromAccessibility(up: true) ?? false
    }

    override func accessibilityPerformDecrement() -> Bool {
        owner?.stepFromAccessibility(up: false) ?? false
    }
}

final class APSKAppKitStepperView: NSView {
    static let spacing: CGFloat = 8
    /// The value's font, made once for every stepper (a list mounts one
    /// stepper per row).
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)

    let stepper = APSKValueStepper(frame: .zero)
    let valueField: APSKStepperValueView
    let label: NSTextField?
    let roll: APSKDigitRollEffect
    let decimals: Int
    var actionToken: UInt64 = 0
    private var shownValue: Double

    init(label: String, value: Double, minimum: Double, maximum: Double, step: Double, wraps: Bool,
         direction: APSKDigitRollDirection) {
        self.label = label.isEmpty ? nil : NSTextField(labelWithString: label)
        let places = APSKAppKitStepperView.decimals(of: step)
        self.decimals = places
        self.roll = APSKDigitRollEffect(direction: direction)
        self.shownValue = value
        self.valueField = APSKStepperValueView(text: Self.format(value, decimals: places), font: Self.valueFont)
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
        valueField.translatesAutoresizingMaskIntoConstraints = true
        // The stepper names itself; VoiceOver reads its value from the
        // stepper, not from the value beside it.
        if let field = self.label {
            field.setAccessibilityElement(false)
            addSubview(field)
        }
        addSubview(valueField)
        // The live NSStepper joins the window only while a person uses it;
        // until then its picture stands in (APSKStepperFace).
        addSubview(face)
        stepper.didResignFocus = { [weak self] in self?.releaseLiveStepperWhenIdle() }
        setAccessibilityElement(false)
        if let layer = valueField.layer {
            APSKEffectHost.attach(roll, named: APSKDigitRollEffect.effectName, to: layer)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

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
        Self.format(value, decimals: decimals)
    }

    static func format(_ value: Double, decimals: Int) -> String {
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
        let font = valueField.font
        let widest = [stepper.minValue, stepper.maxValue].map { format($0) }.max { $0.count < $1.count } ?? ""
        let sample = String(repeating: "0", count: widest.count)
        let size = (sample as NSString).size(withAttributes: [.font: font])
        return ceil(size.width) + 8
    }

    private var rowSize: NSSize {
        let valueHeight = APSKStepperValueView.lineHeight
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
        let valueHeight = APSKStepperValueView.lineHeight
        valueField.frame = NSRect(x: x, y: (row.height - valueHeight) / 2, width: valueWidth, height: valueHeight)
        x += valueWidth + Self.spacing
        let stepperFrame = NSRect(x: x, y: (row.height - stepperSize.height) / 2, width: stepperSize.width, height: stepperSize.height)
        if stepper.frame != stepperFrame { stepper.frame = stepperFrame }
        if face.frame != stepperFrame { face.frame = stepperFrame }
        refreshFace()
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
        if !isLive && shownFaceKey?.limit != limitState { refreshFace() }
        stepper.setValueFromApp(value)
        let text = format(value)
        stepper.valueText = text
        guard valueField.stringValue != text else {
            roll.clearPendingRoll()
            return
        }
        valueField.stringValue = text
    }

    /// Steps the value as the control's own increment and decrement do,
    /// for VoiceOver while the picture stands in for the control. False,
    /// as from NSStepper, when the stepper is disabled or held at a limit.
    @discardableResult
    func stepFromAccessibility(up: Bool) -> Bool {
        guard stepper.isEnabled else { return false }
        let step = stepper.increment
        var next = up ? shownValue + step : shownValue - step
        if next > stepper.maxValue {
            next = stepper.valueWraps ? stepper.minValue : stepper.maxValue
        } else if next < stepper.minValue {
            next = stepper.valueWraps ? stepper.maxValue : stepper.minValue
        }
        guard next != shownValue else { return false }
        roll.prepareNextRoll(changeGoesUp: up, side: up ? 1 : -1)
        show(next)
        CallbackBridge.fire(token: actionToken, value: next)
        NSAccessibility.post(element: face, notification: .valueChanged)
        return true
    }

    // MARK: - The live control and its picture

    /// The stepper's picture of each look, for every stepper in the app.
    private static var faceImages: [APSKStepperFaceKey: CGImage] = [:]
    /// Looks no picture could be taken of: those steppers stay live.
    private static var faceUnavailable: Set<APSKStepperFaceKey> = []
    private static var faceObservers: [NSObjectProtocol] = []
    /// Every stepper view in a window, so a look change reaches the ones on
    /// screen.
    private static let steppersInWindows = NSHashTable<APSKAppKitStepperView>.weakObjects()
    /// Counts the times the pictures were thrown away (tests).
    static private(set) var faceGeneration = 0

    private(set) lazy var face = APSKStepperFace(owner: self)
    /// True while the live NSStepper is in the window.
    private(set) var isLive = false
    private var shownFaceKey: APSKStepperFaceKey?
    private var windowObservers: [NSObjectProtocol] = []
    private var pointerArea: NSTrackingArea?

    /// Posts accessibility notifications; tests replace it to watch them.
    static var postAccessibility: (Any, NSAccessibility.Notification, [NSAccessibility.NotificationUserInfoKey: Any]?) -> Void = {
        element, notification, info in
        if let info {
            NSAccessibility.post(element: element, notification: notification, userInfo: info)
        } else {
            NSAccessibility.post(element: element, notification: notification)
        }
    }

    /// Whether VoiceOver is running; tests replace it. The app cannot see
    /// where VoiceOver's cursor is, so while VoiceOver runs a live control
    /// stays in once it has joined, and the pointer alone swaps nothing.
    static var voiceOverIsRunning: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }

    /// Where the shown value sits in a non-wrapping range.
    private var limitState: Int {
        guard !stepper.valueWraps else { return 0 }
        if shownValue <= stepper.minValue { return -1 }
        if shownValue >= stepper.maxValue { return 1 }
        return 0
    }

    /// The look the picture depends on, in the stepper's current window.
    private func faceKey() -> APSKStepperFaceKey? {
        guard let window else { return nil }
        let windowState = window.isKeyWindow ? 2 : (window.isMainWindow ? 1 : 0)
        let workspace = NSWorkspace.shared
        return APSKStepperFaceKey(
            appearance: effectiveAppearance.name.rawValue, scale: window.backingScaleFactor,
            controlSize: stepper.controlSize.rawValue, enabled: stepper.isEnabled,
            windowState: NSApp.isActive ? windowState : -1 - windowState,
            increaseContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
            reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency,
            limit: limitState)
    }

    /// Shows the picture for the stepper's current look, taking it first
    /// when no stepper in the app has yet.
    func refreshFace() {
        guard !isLive, let key = faceKey(), !face.frame.isEmpty else { return }
        if key == shownFaceKey { return }
        if let image = Self.faceImages[key] ?? takeFacePicture(for: key) {
            shownFaceKey = key
            face.show(image, scale: key.scale)
        } else {
            // No picture of this look: the live control draws itself.
            engageLiveStepper()
        }
    }

    #if DEBUG
    /// How the last picture was taken (tests).
    static private(set) var lastFaceCapture = ""
    #endif

    private static func noteCapture(_ method: String) {
        #if DEBUG
        lastFaceCapture = method
        #endif
    }

    /// Takes the picture with a real NSStepper placed where this stepper's
    /// control sits, so the window, appearance and scale are this one's. The
    /// model shows the same limit as this stepper (see `limit`).
    private func takeFacePicture(for key: APSKStepperFaceKey) -> CGImage? {
        if Self.faceUnavailable.contains(key) { return nil }
        let model = NSStepper(frame: face.frame)
        model.controlSize = stepper.controlSize
        model.isEnabled = stepper.isEnabled
        model.minValue = 0
        model.maxValue = 2
        model.valueWraps = false
        model.doubleValue = Double(1 + key.limit)
        addSubview(model, positioned: .below, relativeTo: face)
        model.layoutSubtreeIfNeeded()
        model.displayIfNeeded()
        defer { model.removeFromSuperview() }
        var image: CGImage?
        if let rep = model.bitmapImageRepForCachingDisplay(in: model.bounds) {
            model.cacheDisplay(in: model.bounds, to: rep)
            if let drawn = rep.cgImage, Self.hasInk(drawn) {
                image = drawn
                Self.noteCapture("cacheDisplay")
            }
        }
        if image == nil, let layer = model.layer {
            image = Self.render(layer, size: model.bounds.size, scale: key.scale)
            if image != nil { Self.noteCapture("layer.render") }
        }
        if let image {
            Self.faceImages[key] = image
            Self.observeLookChanges()
        } else {
            Self.faceUnavailable.insert(key)
            Self.noteCapture("none")
        }
        return image
    }

    private static func render(_ layer: CALayer, size: NSSize, scale: CGFloat) -> CGImage? {
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        if layer.contentsAreFlipped() {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        guard let image = context.makeImage(), hasInk(image) else { return nil }
        return image
    }

    /// True when any pixel of *image* is not fully transparent.
    private static func hasInk(_ image: CGImage) -> Bool {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let data = context.data else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height)
        for index in 0..<(width * height) where bytes[index] != 0 { return true }
        return false
    }

    /// A system color or accessibility display change (Increase Contrast,
    /// Reduce Transparency) can redraw every stepper's arrows.
    private static func observeLookChanges() {
        guard faceObservers.isEmpty else { return }
        let forget: (Notification) -> Void = { _ in forgetFacePictures() }
        faceObservers = [
            NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main, using: forget),
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main, using: forget),
        ]
    }

    /// Throws every picture away and has each idle stepper in a window take
    /// its picture again.
    static func forgetFacePictures() {
        faceImages.removeAll()
        faceUnavailable.removeAll()
        faceGeneration += 1
        for view in steppersInWindows.allObjects {
            view.shownFaceKey = nil
            view.refreshFace()
        }
    }

    /// Puts the live NSStepper in the window, over its picture, in the
    /// picture's place in the key view loop.
    func engageLiveStepper(hidingFace: Bool = true) {
        guard !isLive else { return }
        isLive = true
        stepper.takePendingValue()
        stepper.frame = face.frame
        addSubview(stepper, positioned: .above, relativeTo: face)
        swapKeyViewLink(from: face, to: stepper)
        if hidingFace { face.isHidden = true }
        stepper.layoutSubtreeIfNeeded()
        Self.postAccessibility(self, .layoutChanged, [.uiElements: [stepper]])
    }

    /// Hands *old*'s place in the key view loop to *new*: the view before
    /// it now points at *new*, and *new* points at the view after it.
    /// (Setting a view's next key view also sets that view's previous key
    /// view, which is how Shift-Tab finds its way back.)
    private func swapKeyViewLink(from old: NSView, to new: NSView) {
        let previous = old.previousKeyView
        let next = old.nextKeyView
        old.nextKeyView = nil
        new.nextKeyView = next
        if let previous, previous !== new { previous.nextKeyView = new }
    }

    /// Takes the live NSStepper out of the window once the pointer has gone,
    /// no button is held and the control does not have focus.
    func releaseLiveStepperWhenIdle() {
        RunLoop.main.perform(inModes: [.common]) { [weak self] in self?.releaseLiveStepperIfIdle() }
    }

    private func releaseLiveStepperIfIdle() {
        guard isLive, let window, !keepsLiveStepper, !Self.voiceOverIsRunning() else { return }
        if window.firstResponder === stepper || NSEvent.pressedMouseButtons != 0 { return }
        if stepper.isAccessibilityFocused() || (stepper.cell?.isAccessibilityFocused() ?? false) { return }
        let pointer = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if bounds.contains(pointer) { return }
        guard let key = faceKey(), Self.faceImages[key] != nil || takeFacePicture(for: key) != nil else { return }
        isLive = false
        shownFaceKey = nil
        face.isHidden = false
        swapKeyViewLink(from: stepper, to: face)
        stepper.removeFromSuperview()
        refreshFace()
        Self.postAccessibility(self, .layoutChanged, [.uiElements: [face]])
    }

    #if DEBUG
    /// Tests: keeps the live control from leaving the window.
    var keepsLiveStepper = false
    #else
    let keepsLiveStepper = false
    #endif

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if pointerArea == nil {
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            pointerArea = area
        }
    }

    override func mouseEntered(with event: NSEvent) {
        if !keepsSpaceWhileHidden && !Self.voiceOverIsRunning() { engageLiveStepper() }
    }

    override func mouseExited(with event: NSEvent) {
        releaseLiveStepperWhenIdle()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers = []
        shownFaceKey = nil
        guard let window else {
            Self.steppersInWindows.remove(self)
            return
        }
        Self.steppersInWindows.add(self)
        let refresh: (Notification) -> Void = { [weak self] _ in self?.refreshFace() }
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification] {
            windowObservers.append(center.addObserver(forName: name, object: window, queue: .main, using: refresh))
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            windowObservers.append(center.addObserver(forName: name, object: nil, queue: .main, using: refresh))
        }
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshFace()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        refreshFace()
    }

    deinit {
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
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
        // VoiceOver lands on the stepper's cell (an incrementor): it carries the
        // name too.
        if !name.isEmpty {
            view.stepper.setAccessibilityLabel(name)
            view.stepper.cell?.setAccessibilityLabel(name)
        }
        view.stepper.valueText = view.format(value)
        if let identifier = overrides.accessibilityIdentifier {
            view.stepper.setAccessibilityIdentifier(identifier)
            view.stepper.cell?.setAccessibilityIdentifier(identifier)
        }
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
