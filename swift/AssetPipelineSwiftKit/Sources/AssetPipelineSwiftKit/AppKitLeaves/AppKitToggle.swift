// AppKitToggle — `UI::Toggle` as a plain AppKit `NSSwitch` on macOS (phase 3
// of the view-layer plan), or an `NSButton` checkbox for the checkbox style.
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
// A toggle with the button style, a tint, or an override the AppKit
// control cannot draw (background, padding, border, shadow, corner
// radius, frame) keeps the SwiftUI facade.

#if os(macOS)
import AppKit
import Foundation

enum APSKAppKitToggleMetrics {
    static let switchSize: NSSize = NSSwitch(frame: .zero).intrinsicContentSize
    static let checkboxSize: NSSize = {
        let probe = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        return probe.intrinsicContentSize
    }()
    static let labelSpacing: CGFloat = 8
    static let spinnerSlot: CGFloat = 16
    static let spinnerSpacing: CGFloat = 6
}

/// The view a toggle mounts as: optional label, the switch (or checkbox),
/// the spinner slot while it runs actions, and the error line under it.
final class APSKAppKitToggleView: NSView {
    let control: NSControl
    let label: NSTextField?
    let look: APSKAppKitActionLook
    let name: String
    let controlSize: NSSize
    var actionToken: UInt64 = 0
    /// The value the switch shows when Crystal set it last, or the
    /// person's last flip.
    private(set) var isOn: Bool

    init(control: NSControl, controlSize: NSSize, label: String, isOn: Bool, look: APSKAppKitActionLook, name: String) {
        self.control = control
        self.controlSize = controlSize
        self.label = label.isEmpty ? nil : NSTextField(labelWithString: label)
        self.look = look
        self.name = name
        self.isOn = isOn
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        if let field = self.label { addSubview(field) }
        addSubview(control)
        addSubview(look.spinner)
        addSubview(look.errorLine)
        setAccessibilityElement(false)
        look.onChange = { [weak self] in self?.showPhase() }
        showValue()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    private var rowSize: NSSize {
        var width = controlSize.width
        var height = controlSize.height
        if let field = label {
            let size = field.intrinsicContentSize
            width += size.width + APSKAppKitToggleMetrics.labelSpacing
            height = max(height, size.height)
        }
        if look.runsActions { width += APSKAppKitToggleMetrics.spinnerSpacing + APSKAppKitToggleMetrics.spinnerSlot }
        return NSSize(width: width, height: height)
    }

    override var intrinsicContentSize: NSSize {
        let row = rowSize
        guard !look.errorLine.isHidden else { return row }
        let error = look.errorLine.intrinsicContentSize
        return NSSize(width: max(row.width, error.width), height: row.height + 4 + error.height)
    }

    override func layout() {
        super.layout()
        let row = rowSize
        var x: CGFloat = 0
        if let field = label {
            let size = field.intrinsicContentSize
            field.frame = NSRect(x: 0, y: (row.height - size.height) / 2, width: size.width, height: size.height)
            x = size.width + APSKAppKitToggleMetrics.labelSpacing
        }
        control.frame = NSRect(x: x, y: (row.height - controlSize.height) / 2, width: controlSize.width, height: controlSize.height)
        x += controlSize.width + APSKAppKitToggleMetrics.spinnerSpacing
        let slot = APSKAppKitToggleMetrics.spinnerSlot
        look.spinner.frame = NSRect(x: x, y: (row.height - slot) / 2, width: slot, height: slot)
        if !look.errorLine.isHidden {
            let error = look.errorLine.intrinsicContentSize
            look.errorLine.frame = NSRect(x: 0, y: row.height + 4, width: max(bounds.width, error.width), height: error.height)
        }
    }

    var isDisabledByScreen = false {
        didSet { showEnabled() }
    }

    /// The control and its label dim together while disabled or busy, as
    /// SwiftUI's `Toggle` draws them.
    private func showEnabled() {
        let isEnabled = !isDisabledByScreen && !look.isBusy
        control.isEnabled = isEnabled
        label?.textColor = isEnabled ? .labelColor : .disabledControlTextColor
    }

    /// Sets the shown value without calling Crystal (Crystal set it).
    func setValueProgrammatically(_ newValue: Bool) {
        isOn = newValue
        showValue()
    }

    private func showValue() {
        let state: NSControl.StateValue = isOn ? .on : .off
        if let toggle = control as? NSSwitch, toggle.state != state { toggle.state = state }
        if let checkbox = control as? NSButton, checkbox.state != state { checkbox.state = state }
    }

    private var shownValue: Bool {
        if let toggle = control as? NSSwitch { return toggle.state == .on }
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
        showEnabled()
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
    static func supports(_ overrides: ToggleOverrides) -> Bool {
        let style = overrides.toggleStyle
        return (style == nil || style == "switch" || style == "checkbox")
            && overrides.foregroundColor == nil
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
        if overrides.toggleStyle == "checkbox" {
            control = NSButton(checkboxWithTitle: "", target: nil, action: nil)
            size = APSKAppKitToggleMetrics.checkboxSize
        } else {
            control = NSSwitch(frame: .zero)
            size = APSKAppKitToggleMetrics.switchSize
        }
        control.translatesAutoresizingMaskIntoConstraints = true
        let name = overrides.apskAccessibilityLabel ?? label
        let view = APSKAppKitToggleView(control: control, controlSize: size, label: label, isOn: isOn,
                                        look: APSKAppKitActionLook(state.actionPhase), name: name)
        view.actionToken = actionToken
        control.target = view
        control.action = #selector(APSKAppKitToggleView.flipped(_:))
        if !name.isEmpty { control.setAccessibilityLabel(name) }
        if let identifier = overrides.accessibilityIdentifier { control.setAccessibilityIdentifier(identifier) }
        view.isDisabledByScreen = overrides.disabled?.boolValue ?? false
        if let opacity = overrides.opacity { view.alphaValue = CGFloat(opacity.doubleValue) }
        // SwiftUI's `.hidden()` keeps the control's space in its stack.
        if let hidden = overrides.hidden, hidden.boolValue {
            view.alphaValue = 0
            view.control.setAccessibilityElement(false)
        }
        state.view = view
        return (view, state)
    }
}

/// Builds a `UI::Toggle`: an AppKit `NSSwitch` (or checkbox) when it draws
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
