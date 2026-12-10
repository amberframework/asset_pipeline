// AppKitToggle — `UI::Toggle` on macOS: the drawn system-look switch
// (AppKitDrawnSwitch.swift) by default, AppKit's own `NSSwitch` for the
// `system` style, or an `NSButton` checkbox for the checkbox style. On
// macOS 26 and 27 `NSSwitch` is SwiftUI-hosted and lays out again on every
// scroll step, which stalls scrolling lists of toggles
// (visible-rows-evidence, session 4), so it is opt-in.
//
// The control draws its own hover, pressed and focus looks. The label sits
// before the control, as SwiftUI's `Toggle` lays it out; with an `action:`
// a spinner slot follows the control (busy) and the error line goes under
// it, from the same `APSKActionPhaseState` the SwiftUI facade uses.
//
// The view lays its parts out by frame, with one intrinsic size, so a
// toggle adds no constraints of its own to the window. The switch's size
// is measured once.
//
// A toggle with the expressive style mounts the layer-drawn expressive
// switch (AppKitExpressiveSwitch.swift) in place of the `NSSwitch`; both
// adopt `APSKSwitchControl`, so everything below treats them alike.
//
// After a failed action (design guide section 2.2) the switch slides back
// to its old value with its own switch motion, and the switch itself
// takes the error color: a system-red tint behind its track and a ring just
// outside it, faded in over 150 ms. The message shows underneath as before,
// and the error color stays until the person flips the switch again.
//
// A toggle with the button style, a tint, or an override the AppKit
// control cannot draw (background, padding, border, shadow, corner
// radius, frame) keeps the SwiftUI facade.

#if os(macOS)
import AppKit
import Foundation

enum APSKAppKitToggleMetrics {
    static let switchSize: NSSize = NSSwitch(frame: .zero).intrinsicContentSize
    static let labelSpacing: CGFloat = 8
    static let spinnerSlot: CGFloat = 16
    static let spinnerSpacing: CGFloat = 6
}

/// The switch a toggle mounts: an `NSSwitch` that tells the effects on its
/// toggle when it is pressed (AppKit's highlight, `APSKAppKitPressRelay`)
/// and when it takes or loses the keyboard focus. It keeps AppKit's own
/// mouse handling (no `mouseDown` override).
final class APSKAppKitSwitch: NSSwitch {
    weak var effectStates: APSKEffectStateObservers?

    override var isHighlighted: Bool {
        didSet { APSKAppKitPressRelay.highlightChanged(isHighlighted, effectStates: effectStates) }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { effectStates?.setFocused(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { effectStates?.setFocused(false) }
        return resigned
    }
}

extension APSKAppKitSwitch: APSKSwitchControl {
    var isShownOn: Bool { state == .on }

    /// A jump sets the state; a flip or revert goes through the animator
    /// proxy (AppKit's own switch motion, `NSSwitch.h`), whose length is
    /// AppKit's: about 290 ms on macOS 26, which ignores an animation
    /// context's duration. With Reduce Motion on, the switch cross-fades to
    /// the new value over 100 ms instead (design guide section 1.6).
    func setSwitchState(_ isOn: Bool, motion: APSKSwitchMotion, reducesMotion: Bool) {
        let newState: NSControl.StateValue = isOn ? .on : .off
        switch motion {
        case .none:
            state = newState
        case .flip, .revert:
            guard reducesMotion else {
                animator().state = newState
                return
            }
            layer?.add(APSKEffectEnvironment.reducedMotionCrossFade(), forKey: kCATransition)
            state = newState
        }
    }
}

/// The checkbox a toggle with the checkbox style mounts, with the same
/// effect hooks as `APSKAppKitSwitch`.
final class APSKAppKitCheckbox: NSButton {
    weak var effectStates: APSKEffectStateObservers?

    override var isHighlighted: Bool {
        didSet { APSKAppKitPressRelay.highlightChanged(isHighlighted, effectStates: effectStates) }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { effectStates?.setFocused(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { effectStates?.setFocused(false) }
        return resigned
    }
}

/// One part of a switch's error mark, in the system red of the view's own
/// appearance (resolved in `updateLayer`, so it follows light and dark).
final class APSKAppKitSwitchErrorPart: NSView {
    enum Part {
        /// Behind the switch's track, which is translucent while off.
        case trackTint
        /// A ring just outside the track, which shows over any track color.
        case ring
    }

    static let trackTintAlpha: CGFloat = 0.3
    static let ringWidth: CGFloat = 2
    let part: Part

    init(_ part: Part) {
        self.part = part
        super.init(frame: .zero)
        wantsLayer = true
        alphaValue = 0
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = bounds.height / 2
        switch part {
        case .trackTint:
            layer.backgroundColor = NSColor.systemRed.withAlphaComponent(Self.trackTintAlpha).cgColor
        case .ring:
            layer.borderColor = NSColor.systemRed.cgColor
            layer.borderWidth = Self.ringWidth
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true // the corner radius follows the height
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A switch (`NSSwitch` or the expressive switch) with its error mark: the
/// track tint under the switch and the ring around it. The well is the
/// switch's frame grown by the ring (`markOutset` on each side), so the
/// toggle's layout does not change. Both switches have capsule tracks, so
/// the mark fits either. The mark is made the first time it shows: a switch
/// whose action never fails mounts the switch alone (C6a-evidence/mount-cost).
class APSKSwitchWell: NSView {
    /// The ring's 1-point gap from the track plus its width.
    static let markOutset: CGFloat = 1 + APSKAppKitSwitchErrorPart.ringWidth
    /// `duration-fast` (150 ms), with `ease-out` in and `ease-standard`
    /// out: the design guide's error-color timing.
    static let errorFadeSeconds: TimeInterval = 0.15
    static let errorFadeIn = CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1)
    static let errorFadeOut = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1)

    let switchControl: NSControl & APSKSwitchControl
    /// The track tint under the switch and the ring around it; nil until
    /// the mark first shows.
    private(set) var errorMark: (trackTint: APSKAppKitSwitchErrorPart, ring: APSKAppKitSwitchErrorPart)?
    private(set) var showsError = false

    init(_ switchControl: NSControl & APSKSwitchControl) {
        self.switchControl = switchControl
        super.init(frame: .zero)
        addSubview(switchControl)
        setAccessibilityElement(false)
    }

    /// The error mark, made and added (tint below the switch, ring above
    /// it) on first use, drawn clear.
    private func madeErrorMark() -> (trackTint: APSKAppKitSwitchErrorPart, ring: APSKAppKitSwitchErrorPart) {
        if let errorMark { return errorMark }
        let mark = (trackTint: APSKAppKitSwitchErrorPart(.trackTint), ring: APSKAppKitSwitchErrorPart(.ring))
        addSubview(mark.trackTint, positioned: .below, relativeTo: switchControl)
        addSubview(mark.ring, positioned: .above, relativeTo: switchControl)
        errorMark = mark
        placeErrorMark()
        return mark
    }

    private func placeErrorMark() {
        guard let errorMark else { return }
        errorMark.trackTint.frame = bounds.insetBy(dx: Self.markOutset, dy: Self.markOutset)
        errorMark.ring.frame = bounds
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        switchControl.frame = bounds.insetBy(dx: Self.markOutset, dy: Self.markOutset)
        placeErrorMark()
    }

    /// Fades the error mark in or out; outside a window it is set at once.
    func showError(_ shows: Bool) {
        guard shows != showsError else { return }
        showsError = shows
        let alpha: CGFloat = shows ? 1 : 0
        let mark = madeErrorMark()
        guard window != nil else {
            mark.trackTint.alphaValue = alpha
            mark.ring.alphaValue = alpha
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.errorFadeSeconds
            context.timingFunction = shows ? Self.errorFadeIn : Self.errorFadeOut
            mark.trackTint.animator().alphaValue = alpha
            mark.ring.animator().alphaValue = alpha
        }
    }
}

/// The well around AppKit's `NSSwitch`.
final class APSKAppKitSwitchWell: APSKSwitchWell {
    let toggle: NSSwitch

    init(_ toggle: APSKAppKitSwitch) {
        self.toggle = toggle
        super.init(toggle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// The view a toggle mounts as: the switch with its optional label before
/// it (or a checkbox, which carries its own title after the box, as
/// SwiftUI's checkbox does), the spinner slot while it runs actions, and
/// the error line under it.
final class APSKAppKitToggleView: NSView, APSKFittingWidthCaching {
    let control: NSControl
    /// The fitting width a row keeps for the toggle. Its intrinsic size reads
    /// the control's size measured at creation and the label's text, both
    /// fixed then, and the phase parts, which invalidate it.
    let fittingWidthCache = APSKFittingWidthCache()
    /// The switch's well (track tint and error ring), for either switch;
    /// nil for a checkbox.
    let switchWell: APSKSwitchWell?
    /// The well around AppKit's `NSSwitch`; nil for the expressive switch
    /// and the checkbox.
    var well: APSKAppKitSwitchWell? { switchWell as? APSKAppKitSwitchWell }
    let label: NSTextField?
    let look: APSKAppKitActionLook
    let name: String
    let controlSize: NSSize
    var actionToken: UInt64 = 0
    /// Whether Reduce Motion is on (the platform setting, or the effects'
    /// override); a failed action's revert then cross-fades instead of
    /// sliding, as every effect does. Read at each revert.
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }
    /// The value the switch shows when Crystal set it last, or the
    /// person's last flip.
    private(set) var isOn: Bool
    /// Set when a failure lands; the next value Crystal sets is the old
    /// value put back, which slides. Any later set jumps as usual.
    private var revertIsPending = false
    /// A value Crystal set while the action was still pending or busy (the
    /// busy floor holds the outcome back): shown when the outcome lands, so
    /// the switch slides back with the error instead of jumping under the
    /// spinner.
    private var valueAwaitingOutcome: Bool? = nil
    private var shownPhase: APSKActionPhaseKind = .idle

    init(control: NSControl, controlSize: NSSize, label: String, isOn: Bool, look: APSKAppKitActionLook, name: String) {
        self.control = control
        if let appKitSwitch = control as? APSKAppKitSwitch {
            self.switchWell = APSKAppKitSwitchWell(appKitSwitch)
        } else {
            self.switchWell = (control as? NSControl & APSKSwitchControl).map { APSKSwitchWell($0) }
        }
        self.controlSize = controlSize
        self.label = label.isEmpty ? nil : NSTextField(labelWithString: label)
        self.look = look
        self.name = name
        self.isOn = isOn
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        if let field = self.label {
            // The switch carries the name; VoiceOver reads it once.
            field.setAccessibilityElement(false)
            addSubview(field)
        }
        addSubview(switchWell ?? control)
        setAccessibilityElement(false)
        look.onPartsMade = { [weak self] in self?.addPhaseParts() }
        if look.hasParts { addPhaseParts() }
        look.onChange = { [weak self] in self?.showPhase() }
        showValue()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The spinner beside the control and the error line under it, added
    /// when the look makes them.
    private func addPhaseParts() {
        addSubview(look.spinner)
        addSubview(look.errorLine)
        needsLayout = true
    }

    override var isFlipped: Bool { true }

    /// A move into or out of a row changes the room kept for the error line.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        invalidateIntrinsicContentSize()
    }

    /// The label's drawn size. On macOS 26 a label's intrinsic width is its
    /// text alone, without the cell's 2-point padding on each side; a
    /// layer-backed label laid out at that width cuts off its last letter.
    /// Measured once per text and font: a list row asks for the toggle's
    /// size each time a patch measures the row again (AppKitRowLine.swift).
    private func labelSize(_ field: NSTextField) -> NSSize {
        let text = field.stringValue
        let font = field.font
        if let measuredLabel, measuredLabel.text == text, measuredLabel.font == font { return measuredLabel.size }
        let cell = field.cell?.cellSize ?? field.intrinsicContentSize
        let size = NSSize(width: ceil(cell.width), height: ceil(cell.height))
        measuredLabel = (text, font, size)
        return size
    }

    /// The text and font the label's size was measured for.
    private var measuredLabel: (text: String, font: NSFont?, size: NSSize)?

    private var rowSize: NSSize {
        var width = controlSize.width
        var height = controlSize.height
        if let field = label {
            let size = labelSize(field)
            width += size.width + APSKAppKitToggleMetrics.labelSpacing
            height = max(height, size.height)
        }
        if look.runsActions { width += APSKAppKitToggleMetrics.spinnerSpacing + APSKAppKitToggleMetrics.spinnerSlot }
        return NSSize(width: width, height: height)
    }

    override func invalidateIntrinsicContentSize() {
        fittingWidthCache.drop()
        super.invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        let row = rowSize
        guard let error = look.errorSlot(in: self) else { return row }
        return NSSize(width: max(row.width, error.width), height: row.height + 4 + error.height)
    }

    override func layout() {
        super.layout()
        let row = rowSize
        var x: CGFloat = 0
        if let field = label {
            let size = labelSize(field)
            field.frame = NSRect(x: 0, y: (row.height - size.height) / 2, width: size.width, height: size.height)
            x = size.width + APSKAppKitToggleMetrics.labelSpacing
        }
        let controlFrame = NSRect(x: x, y: (row.height - controlSize.height) / 2, width: controlSize.width, height: controlSize.height)
        if let well = switchWell {
            let outset = APSKSwitchWell.markOutset
            well.frame = controlFrame.insetBy(dx: -outset, dy: -outset)
        } else {
            control.frame = controlFrame
        }
        guard look.hasParts else { return }
        x += controlSize.width + APSKAppKitToggleMetrics.spinnerSpacing
        let slot = APSKAppKitToggleMetrics.spinnerSlot
        look.spinner.frame = NSRect(x: x, y: (row.height - slot) / 2, width: slot, height: slot)
        if !look.errorLine.isHidden {
            let error = look.errorLine.intrinsicContentSize
            look.errorLine.frame = NSRect(x: 0, y: row.height + 4, width: max(bounds.width, error.width), height: error.height)
        }
    }

    var isDisabledByScreen = false {
        didSet {
            showEnabled()
            look.actionPhase.effectStates.setDisabled(isDisabledByScreen)
        }
    }

    /// The control and its label dim together while disabled or busy, as
    /// SwiftUI's `Toggle` draws them.
    private func showEnabled() {
        let isEnabled = !isDisabledByScreen && !look.isBusy
        control.isEnabled = isEnabled
        label?.textColor = isEnabled ? .labelColor : .disabledControlTextColor
    }

    /// Sets the shown value without calling Crystal (Crystal set it). After
    /// a failed action (Crystal puts the old value back) the switch moves
    /// back instead of jumping.
    func setValueProgrammatically(_ newValue: Bool) {
        if look.phase == .pending || look.phase == .busy {
            valueAwaitingOutcome = newValue
            return
        }
        valueAwaitingOutcome = nil
        isOn = newValue
        let reverts = revertIsPending
        revertIsPending = false
        showValue(revertsAFailure: reverts)
    }

    /// SwiftUI's `.hidden()`: the toggle keeps its space, but is not drawn
    /// and takes no clicks and no keyboard focus.
    var keepsSpaceWhileHidden = false {
        didSet {
            alphaValue = keepsSpaceWhileHidden ? 0 : 1
            control.refusesFirstResponder = keepsSpaceWhileHidden
            control.setAccessibilityElement(!keepsSpaceWhileHidden)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        keepsSpaceWhileHidden ? nil : super.hitTest(point)
    }

    private func showValue(revertsAFailure: Bool = false) {
        if let toggle = control as? NSControl & APSKSwitchControl, toggle.isShownOn != isOn {
            if revertsAFailure && window != nil {
                look.actionPhase.effectStates.sendRevert()
                toggle.setSwitchState(isOn, motion: .revert, reducesMotion: reducesMotion())
            } else {
                toggle.setSwitchState(isOn, motion: .none, reducesMotion: false)
            }
        }
        let state: NSControl.StateValue = isOn ? .on : .off
        if let checkbox = control as? NSButton, checkbox.state != state { checkbox.state = state }
    }

    private var shownValue: Bool {
        if let toggle = control as? NSControl & APSKSwitchControl { return toggle.isShownOn }
        if let checkbox = control as? NSButton { return checkbox.state == .on }
        return isOn
    }

    /// The person flipped the control. A pending or busy action puts the
    /// flip back, as in the SwiftUI facade.
    @objc func flipped(_ sender: Any?) {
        let newValue = shownValue
        guard look.actionPhase.begin() else {
            showValue()
            return
        }
        isOn = newValue
        CallbackBridge.fire(token: actionToken, value: newValue ? 1.0 : 0.0)
    }

    private func showPhase() {
        if look.phase != shownPhase {
            revertIsPending = look.phase == .error
            shownPhase = look.phase
            if look.phase != .pending && look.phase != .busy, let held = valueAwaitingOutcome {
                valueAwaitingOutcome = nil
                setValueProgrammatically(held)
            }
        }
        showEnabled()
        switchWell?.showError(look.phase == .error)
        if !name.isEmpty { control.setAccessibilityLabel(look.isBusy ? "\(name), busy" : name) }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}

/// The AppKit toggle's reactive state: the action phase, and the value
/// setter Crystal's patch and outcome call.
@objc(APSKAppKitToggleState)
public final class APSKAppKitToggleState: NSObject, APSKActionPhaseCarrier, APSKToggleValueCarrier {
    public let actionPhase = APSKActionPhaseState()
    weak var view: APSKAppKitToggleView?

    public func apskSetValueProgrammatically(_ isOn: Bool) {
        view?.setValueProgrammatically(isOn)
    }
}

enum APSKAppKitToggleFactory {
    /// The machined look a toggle's `drawnAppearance` names, or nil for the
    /// native switch.
    static func machinedAppearance(_ overrides: ToggleOverrides) -> APSKMachinedSwitch.Appearance? {
        overrides.drawnAppearance.flatMap { APSKMachinedSwitch.Appearance(rawValue: $0) }
    }

    static func supports(_ overrides: ToggleOverrides) -> Bool {
        // A machined switch draws its own fixed-size track in its own
        // colors; size limits set the host around it, which the renderer
        // constrains.
        if machinedAppearance(overrides) != nil {
            return overrides.foregroundColor == nil && overrides.backgroundColor == nil
                && overrides.borderWidth == nil && overrides.borderColor == nil
        }
        let style = overrides.toggleStyle
        return (style == nil || style == "switch" || style == "system" || style == "checkbox" || style == "expressive")
            && overrides.foregroundColor == nil
            // NSSwitch has no public tint; a brand accent keeps the SwiftUI
            // facade, which takes it through `.tint` (ControlAccent).
            && ControlAccent.color(explicit: nil) == nil
            && overrides.backgroundColor == nil && overrides.cornerRadius == nil
            && overrides.paddingTop == nil && overrides.paddingLeading == nil
            && overrides.paddingBottom == nil && overrides.paddingTrailing == nil
            && overrides.borderWidth == nil && overrides.borderColor == nil
            && overrides.shadowRadius == nil && overrides.shadowColor == nil
            && overrides.shadowOffsetX == nil && overrides.shadowOffsetY == nil
            && overrides.minWidth == nil && overrides.minHeight == nil
            && overrides.maxWidth == nil && overrides.maxHeight == nil
    }

    static func make(label: String, isOn: Bool, overrides: ToggleOverrides, actionToken: UInt64) -> (APSKAppKitToggleView, APSKAppKitToggleState) {
        let state = APSKAppKitToggleState()
        let control: NSControl
        let size: NSSize
        // The checkbox draws its title after the box, and a click on the
        // title flips it; the switch gets a separate label before it.
        let isCheckbox = overrides.toggleStyle == "checkbox"
        if let machined = machinedAppearance(overrides) {
            let colors = APSKMachinedSwitchColors(
                track: (overrides.drawnTrackColor ?? .quaternaryLabelColor).cgColor,
                knob: (overrides.drawnKnobColor ?? .white).cgColor,
                on: (overrides.drawnOnColor ?? .controlAccentColor).cgColor,
                lamp: (overrides.drawnLampColor ?? .systemYellow).cgColor)
            let toggle = APSKMachinedSwitch(appearance: machined, colors: colors, isOn: isOn)
            toggle.effectStates = state.actionPhase.effectStates
            control = toggle
            size = APSKMachinedSwitch.size(for: machined)
        } else if isCheckbox {
            // `init(frame:)` and a size measured once (AppKitCheckboxEntry.swift):
            // `checkboxWithTitle:` sizes the button to fit and asking each
            // checkbox its size measures it again, about 3 ms a checkbox.
            let checkbox = APSKAppKitCheckbox(frame: .zero)
            APSKAppKitCheckboxMetrics.configure(checkbox, title: label)
            checkbox.effectStates = state.actionPhase.effectStates
            control = checkbox
            size = APSKAppKitCheckboxMetrics.size(of: checkbox, title: label)
        } else if overrides.toggleStyle == "expressive" {
            let toggle = APSKExpressiveSwitch(isOn: isOn)
            toggle.effectStates = state.actionPhase.effectStates
            control = toggle
            size = APSKExpressiveSwitch.trackSize
        } else if overrides.toggleStyle == "system" {
            let toggle = APSKAppKitSwitch(frame: .zero)
            toggle.effectStates = state.actionPhase.effectStates
            control = toggle
            size = APSKAppKitToggleMetrics.switchSize
        } else {
            let toggle = APSKDrawnSwitch(isOn: isOn)
            toggle.effectStates = state.actionPhase.effectStates
            control = toggle
            size = APSKDrawnSwitch.trackSize
        }
        control.translatesAutoresizingMaskIntoConstraints = true
        let name = overrides.apskAccessibilityLabel ?? label
        let view = APSKAppKitToggleView(control: control, controlSize: size, label: isCheckbox ? "" : label, isOn: isOn,
                                        look: APSKAppKitActionLook(state.actionPhase), name: name)
        view.actionToken = actionToken
        // One Reduce Motion seam (the view's) for the switch's own flips too.
        let viewReducesMotion: () -> Bool = { [weak view] in view?.reducesMotion() ?? APSKEffectEnvironment.isReduceMotionOn }
        if let expressive = control as? APSKExpressiveSwitch { expressive.reducesMotion = viewReducesMotion }
        if let drawn = control as? APSKDrawnSwitch { drawn.reducesMotion = viewReducesMotion }
        if let machined = control as? APSKMachinedSwitch { machined.reducesMotion = viewReducesMotion }
        control.target = view
        control.action = #selector(APSKAppKitToggleView.flipped(_:))
        if !name.isEmpty { control.setAccessibilityLabel(name) }
        if let identifier = overrides.accessibilityIdentifier { control.setAccessibilityIdentifier(identifier) }
        view.isDisabledByScreen = overrides.disabled?.boolValue ?? false
        if let opacity = overrides.opacity { view.alphaValue = CGFloat(opacity.doubleValue) }
        // SwiftUI's `.hidden()` keeps the control's space in its stack.
        if let hidden = overrides.hidden, hidden.boolValue { view.keepsSpaceWhileHidden = true }
        state.view = view
        return (view, state)
    }
}

/// Builds a `UI::Toggle`: an AppKit `NSSwitch` (or checkbox, or the
/// expressive switch) when it draws
/// every override the toggle sets, else the SwiftUI facade. Writes a +1
/// retained state through `outState` and returns a +1 retained view.
@_cdecl("apsk_make_appkit_toggle")
public func apskMakeAppKitToggle(
    _ cLabel: UnsafePointer<CChar>?,
    _ isOn: Int32,
    _ overridesPointer: UnsafeMutableRawPointer,
    _ actionToken: UInt64,
    _ outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> UnsafeMutableRawPointer {
    let label = cLabel.map { String(cString: $0) } ?? ""
    let overrides = Unmanaged<ToggleOverrides>.fromOpaque(overridesPointer).takeUnretainedValue()
    guard APSKAppKitToggleFactory.supports(overrides) else {
        let hosted = ToggleFacade.makeReactiveToggle(label: label, isOn: isOn != 0, overrides: overrides,
                                                     actionToken: actionToken, outState: outState)
        return Unmanaged.passRetained(hosted).toOpaque()
    }
    let (view, state) = APSKAppKitToggleFactory.make(label: label, isOn: isOn != 0, overrides: overrides, actionToken: actionToken)
    outState?.pointee = Unmanaged.passRetained(state).toOpaque()
    return Unmanaged.passRetained(view).toOpaque()
}
#endif
