// AppKitButton — `UI::Button` as a plain AppKit `NSButton` on macOS (phase 3
// of the view-layer plan).
//
// AppKit draws the push button's hover, pressed and focus looks itself,
// before any Crystal code runs. Busy, success and error come from the same
// `APSKActionPhaseState` the SwiftUI facade uses (AppKitActionLook.swift).
//
// Mount cost: on macOS 26 an `NSButton` draws its bezel through SwiftUI
// inside AppKit, so its first layout and draw cost about 0.7 ms on an M4.
// Building it with `init(frame:)` skips the 0.6 ms `sizeToFit` of
// `init(title:target:action:)`, and its intrinsic size is the bezel's
// measured once per style plus the title's text width, so Auto Layout does
// not ask the bezel again (phase3-evidence/CONTROL_COST.md).
//
// The AppKit button covers the default, bordered and borderless styles,
// the default role, an SF Symbol, disabled, hidden, opacity and the
// accessibility identifier and label. Any other style, role or override
// (a background, foreground color, corner radius, padding, border,
// shadow, frame or font weight) keeps the SwiftUI facade.

#if os(macOS)
import AppKit
import Foundation

/// The bezel sizes of the push button styles, measured once per style:
/// a stock button's intrinsic size less its title's text width.
enum APSKAppKitButtonMetrics {
    private static var chromeByStyle: [UInt: NSSize] = [:]

    static func chrome(for style: NSButton.BezelStyle, bordered: Bool, font: NSFont) -> NSSize {
        let key = style.rawValue * 2 + (bordered ? 1 : 0)
        if let size = chromeByStyle[key] { return size }
        let probe = NSButton(frame: .zero)
        probe.bezelStyle = style
        probe.isBordered = bordered
        probe.font = font
        probe.title = "Xy"
        let full = probe.intrinsicContentSize
        let size = NSSize(width: full.width - textWidth("Xy", font: font), height: full.height)
        chromeByStyle[key] = size
        return size
    }

    static func textWidth(_ text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

/// The `NSButton` itself. Its intrinsic size is the bezel's (measured once
/// per style) plus the title's width (measured once per title and font); a
/// button with an image asks AppKit.
final class APSKAppKitButton: NSButton {
    var actionToken: UInt64 = 0
    weak var actionPhase: APSKActionPhaseState?
    /// The title as Crystal set it (the button shows none while busy or
    /// done).
    var plainTitle = ""
    /// The symbol as Crystal set it (hidden with the title).
    var plainImage: NSImage? = nil
    /// The size the button keeps while its title is covered.
    var coveredSize: NSSize? = nil
    /// Set while an effect draws the button's surface (the lit button):
    /// the button is borderless, draws its title in this color, and keeps
    /// the push button's size.
    var surfaceForeground: NSColor? = nil

    // Each part that sets the intrinsic size tells the button view, which
    // keeps its fitting width for the row (`APSKFittingWidthCaching`).
    override var title: String { didSet { dropFittingWidth() } }
    override var attributedTitle: NSAttributedString { didSet { dropFittingWidth() } }
    override var font: NSFont? { didSet { dropFittingWidth() } }
    override var controlSize: NSControl.ControlSize { didSet { dropFittingWidth() } }
    override var image: NSImage? { didSet { dropFittingWidth() } }
    override var bezelStyle: NSButton.BezelStyle { didSet { dropFittingWidth() } }
    override var isBordered: Bool { didSet { dropFittingWidth() } }

    /// AppKit invalidates the button itself as it lays out its bezel. That
    /// changes the size only of a button with a symbol, whose size AppKit
    /// measures; a titled button's size is the metrics above.
    override func invalidateIntrinsicContentSize() {
        if image != nil { dropFittingWidth() }
        super.invalidateIntrinsicContentSize()
    }

    private func dropFittingWidth() {
        (superview as? APSKAppKitButtonView)?.fittingWidthCache.drop()
    }

    override var intrinsicContentSize: NSSize {
        if let coveredSize { return coveredSize }
        guard image == nil, let font else { return super.intrinsicContentSize }
        let chrome = surfaceForeground == nil
            ? APSKAppKitButtonMetrics.chrome(for: bezelStyle, bordered: isBordered, font: font)
            : APSKAppKitButtonMetrics.chrome(for: .push, bordered: true, font: font)
        return NSSize(width: chrome.width + titleWidth(font: font), height: chrome.height)
    }

    /// The title and font the title's width was measured for. A list row
    /// asks its controls for their size each time a patch measures the row
    /// again (AppKitRowLine.swift), so the same title is typeset once, not
    /// once per patch.
    private var measuredTitle: (title: String, font: NSFont, width: CGFloat)?

    private func titleWidth(font: NSFont) -> CGFloat {
        if let measuredTitle, measuredTitle.title == plainTitle, measuredTitle.font == font { return measuredTitle.width }
        let width = APSKAppKitButtonMetrics.textWidth(plainTitle, font: font)
        measuredTitle = (plainTitle, font, width)
        return width
    }

    /// The pointer down on the button: effects see `pressed` from AppKit's
    /// highlight until the mouse-up (`APSKAppKitPressRelay`). The button
    /// keeps AppKit's own mouse handling: on macOS 26 a subclass that
    /// overrides `mouseDown` is moved to the old blocking tracking loop.
    override var isHighlighted: Bool {
        didSet { APSKAppKitPressRelay.highlightChanged(isHighlighted, effectStates: actionPhase?.effectStates) }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { actionPhase?.effectStates.setFocused(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { actionPhase?.effectStates.setFocused(false) }
        return resigned
    }

    /// Touch-up (AppKit's action). A pending or busy action drops the tap,
    /// as in the SwiftUI facade.
    @objc func fire(_ sender: Any?) {
        if let actionPhase, !actionPhase.begin() { return }
        CallbackBridge.fire(token: actionToken, value: 0.0)
    }
}

/// Sends `pressed` to a control's effects. AppKit highlights the control at
/// mouse-down, but on macOS 26 a push button clears its highlight without
/// telling anyone, so the press ends at the next mouse-up the window
/// dispatches (one local event monitor for the app, made at the first
/// press). Main thread only.
enum APSKAppKitPressRelay {
    private static weak var pressedStates: APSKEffectStateObservers?
    private static var mouseUpMonitor: Any?

    static func highlightChanged(_ isHighlighted: Bool, effectStates: APSKEffectStateObservers?) {
        // A control with no effect pays this one check, and the app gets no
        // mouse-up monitor until a control with an effect is pressed.
        guard let effectStates, effectStates.hasObservers else { return }
        guard isHighlighted else {
            effectStates.setPressed(false)
            return
        }
        effectStates.setPressed(true)
        if let previous = pressedStates, previous !== effectStates { previous.setPressed(false) }
        pressedStates = effectStates
        if mouseUpMonitor == nil {
            mouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { event in
                pressedStates?.setPressed(false)
                pressedStates = nil
                return event
            }
        }
    }
}

/// The view a button mounts as: the `NSButton`, with the busy spinner and
/// check mark over its title and the error line under it. A button
/// without an action never shows them, but keeps the same view so the
/// phase can start on a later render.
final class APSKAppKitButtonView: NSView, APSKFittingWidthCaching, APSKEffectSurfaceHost {
    let button: APSKAppKitButton
    let look: APSKAppKitActionLook
    let fittingWidthCache = APSKFittingWidthCache()
    /// The app's accessibility label, when it set one.
    let fixedName: String?
    /// The effect drawing the surface hears about layout through this.
    var onEffectSurfaceChange: (() -> Void)?
    /// Whether the button had a border before an effect took its surface.
    private var wasBordered = true
    private var tintBeforeSurface: NSColor?

    /// What VoiceOver reads: the app's label, else the current title, else
    /// the symbol's description.
    var name: String {
        if let fixedName { return fixedName }
        if !button.plainTitle.isEmpty { return button.plainTitle }
        return button.plainImage?.accessibilityDescription ?? ""
    }

    init(button: APSKAppKitButton, look: APSKAppKitActionLook, fixedName: String?) {
        self.button = button
        self.look = look
        self.fixedName = fixedName
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        setAccessibilityElement(false)
        look.onPartsMade = { [weak self] in self?.addPhaseParts() }
        if look.hasParts { addPhaseParts() }
        look.onChange = { [weak self] in self?.showPhase() }
    }

    /// The spinner, check mark and progress bar over the button, and the
    /// error line under it, added when the look makes them.
    private func addPhaseParts() {
        for overlay in [look.spinner, look.checkMark, look.progressBar] as [NSView] { button.addSubview(overlay) }
        addSubview(look.errorLine)
        needsLayout = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// A move into or out of a row changes the room kept for the error line.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        let size = button.intrinsicContentSize
        guard let error = look.errorSlot(in: self) else { return size }
        return NSSize(width: max(size.width, error.width), height: size.height + 4 + error.height)
    }

    override var firstBaselineOffsetFromTop: CGFloat { button.firstBaselineOffsetFromTop }

    override func invalidateIntrinsicContentSize() {
        fittingWidthCache.drop()
        super.invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        let size = button.intrinsicContentSize
        button.frame = NSRect(x: 0, y: 0, width: bounds.width, height: size.height)
        // The bezel moved: an effect drawing the surface follows it, whether
        // or not this button has made its action parts.
        defer { onEffectSurfaceChange?() }
        guard look.hasParts else { return }
        let spinnerSize: CGFloat = 16
        look.spinner.frame = NSRect(x: (bounds.width - spinnerSize) / 2, y: (size.height - spinnerSize) / 2,
                                    width: spinnerSize, height: spinnerSize)
        // The symbol's own size (an `NSImageView` reports a shorter
        // intrinsic height for SF Symbols).
        let check = look.checkMark.image?.size ?? .zero
        look.checkMark.frame = NSRect(x: (bounds.width - check.width) / 2, y: (size.height - check.height) / 2,
                                      width: check.width, height: check.height)
        look.progressBar.frame = NSRect(x: 6, y: size.height - 6, width: max(bounds.width - 12, 0), height: 4)
        if !look.errorLine.isHidden {
            let error = look.errorLine.intrinsicContentSize
            look.errorLine.frame = NSRect(x: 0, y: size.height + 4, width: max(bounds.width, error.width), height: error.height)
        }
    }

    // MARK: - APSKEffectSurfaceHost

    /// The button's bezel, in this view's (and its layer's) coordinates.
    var effectSurfaceFrame: CGRect { button.frame }

    func effectDidTakeSurface(foreground: CGColor) {
        if button.surfaceForeground == nil {
            wasBordered = button.isBordered
            tintBeforeSurface = button.contentTintColor
        }
        button.surfaceForeground = NSColor(cgColor: foreground) ?? .white
        button.isBordered = false
        button.contentTintColor = button.surfaceForeground
        showTitle()
        button.invalidateIntrinsicContentSize()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    func effectDidReleaseSurface() {
        guard button.surfaceForeground != nil else { return }
        button.surfaceForeground = nil
        button.isBordered = wasBordered
        button.contentTintColor = tintBeforeSurface
        showTitle()
        button.invalidateIntrinsicContentSize()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    func setTitle(_ title: String) {
        button.plainTitle = title
        button.coveredSize = nil
        showTitle()
        showAccessibilityName()
        button.invalidateIntrinsicContentSize()
        invalidateIntrinsicContentSize()
    }

    /// While busy or done the spinner or check mark takes the title's
    /// place, and the button keeps the size its title gave it. (A disabled
    /// button draws any title in the disabled color, so the title is
    /// taken out rather than drawn clear.)
    private func showTitle() {
        if look.coversTitle {
            if button.coveredSize == nil { button.coveredSize = button.intrinsicContentSize }
            button.title = ""
            button.image = nil
        } else {
            button.coveredSize = nil
            button.image = button.plainImage
            if let foreground = button.surfaceForeground {
                let centered = NSMutableParagraphStyle()
                centered.alignment = .center
                button.attributedTitle = NSAttributedString(string: button.plainTitle, attributes: [
                    .foregroundColor: foreground,
                    .font: button.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
                    .paragraphStyle: centered,
                ])
            } else {
                button.title = button.plainTitle
            }
        }
    }

    var isDisabledByScreen = false {
        didSet {
            button.isEnabled = !isDisabledByScreen && !look.isBusy
            look.actionPhase.effectStates.setDisabled(isDisabledByScreen)
        }
    }

    /// SwiftUI's `.hidden()`: the button keeps its space, but is not drawn
    /// and takes no clicks and no keyboard focus.
    var keepsSpaceWhileHidden = false {
        didSet {
            alphaValue = keepsSpaceWhileHidden ? 0 : 1
            button.refusesFirstResponder = keepsSpaceWhileHidden
            button.setAccessibilityElement(!keepsSpaceWhileHidden)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        keepsSpaceWhileHidden ? nil : super.hitTest(point)
    }

    private func showAccessibilityName() {
        let name = self.name
        button.setAccessibilityLabel(name.isEmpty ? nil : (look.isBusy ? "\(name), busy" : name))
    }

    private func showPhase() {
        showTitle()
        button.isEnabled = !isDisabledByScreen && !look.isBusy
        showAccessibilityName()
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}

/// The AppKit button's reactive state: the action phase, and the setters
/// Crystal's patch calls. The view tree owns the views.
@objc(APSKAppKitButtonState)
public final class APSKAppKitButtonState: NSObject, APSKActionPhaseCarrier, APSKButtonStateCarrier {
    public let actionPhase = APSKActionPhaseState()
    weak var view: APSKAppKitButtonView?

    public func apskSetLabel(_ label: String) {
        guard let view, view.button.plainTitle != label else { return }
        view.setTitle(label)
    }

    public func apskSetDisabled(_ isDisabled: Bool) {
        view?.isDisabledByScreen = isDisabled
    }
}

enum APSKAppKitButtonFactory {
    /// Whether the AppKit button draws everything *overrides* asks for.
    static func supports(_ overrides: ButtonOverrides) -> Bool {
        let style = overrides.style
        return (style == nil || style == "bordered" || style == "borderless")
            && (overrides.role == nil || overrides.role == "default")
            && overrides.fontWeight == nil
            && overrides.backgroundColor == nil && overrides.foregroundColor == nil
            && overrides.cornerRadius == nil
            && overrides.paddingTop == nil && overrides.paddingLeading == nil
            && overrides.paddingBottom == nil && overrides.paddingTrailing == nil
            && overrides.borderWidth == nil && overrides.borderColor == nil
            && overrides.shadowRadius == nil && overrides.shadowColor == nil
            && overrides.shadowOffsetX == nil && overrides.shadowOffsetY == nil
            && overrides.minWidth == nil && overrides.minHeight == nil
            && overrides.maxWidth == nil && overrides.maxHeight == nil
    }

    static func make(label: String, overrides: ButtonOverrides, actionToken: UInt64) -> (APSKAppKitButtonView, APSKAppKitButtonState) {
        let state = APSKAppKitButtonState()
        let button = APSKAppKitButton(frame: .zero)
        button.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        if let theme = NativeTheme.current {
            button.font = NSFont(name: theme.interfaceFace, size: theme.bodySize) ?? button.font
            button.contentTintColor = theme.optional(\.primary)
        }
        if overrides.style == "borderless" {
            button.isBordered = false
            // SwiftUI's borderless buttons take the tint (the brand, when
            // one is installed, else the accent color).
            button.contentTintColor = APSKThemeMountColors.current.controlAccent ?? .controlAccentColor
        } else {
            button.bezelStyle = .push
        }
        if let symbol = overrides.symbolName,
           let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            button.plainImage = image
            button.image = image
            button.imagePosition = .imageLeading
        }
        button.actionToken = actionToken
        button.actionPhase = state.actionPhase
        if let key = overrides.keyEquivalent {
            button.keyEquivalent = key
            button.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: UInt(overrides.keyEquivalentModifierMask?.uint64Value ?? 0))
        }
        button.target = button
        button.action = #selector(APSKAppKitButton.fire(_:))
        button.translatesAutoresizingMaskIntoConstraints = true
        let view = APSKAppKitButtonView(button: button, look: APSKAppKitActionLook(state.actionPhase),
                                        fixedName: overrides.apskAccessibilityLabel)
        view.setTitle(label)
        view.isDisabledByScreen = overrides.disabled?.boolValue ?? false
        if let identifier = overrides.accessibilityIdentifier { button.setAccessibilityIdentifier(identifier) }
        if let opacity = overrides.opacity { view.alphaValue = CGFloat(opacity.doubleValue) }
        // SwiftUI's `.hidden()` keeps the control's space in its stack.
        if let hidden = overrides.hidden, hidden.boolValue { view.keepsSpaceWhileHidden = true }
        state.view = view
        return (view, state)
    }
}

/// Builds a `UI::Button`: a plain AppKit `NSButton` when it draws every
/// override the button sets, else the SwiftUI facade. Writes a +1 retained
/// state through `outState` and returns a +1 retained view.
@_cdecl("apsk_make_appkit_button")
public func apskMakeAppKitButton(
    _ cLabel: UnsafePointer<CChar>?,
    _ overridesPointer: UnsafeMutableRawPointer,
    _ actionToken: UInt64,
    _ outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> UnsafeMutableRawPointer {
    let label = cLabel.map { String(cString: $0) } ?? ""
    let overrides = Unmanaged<ButtonOverrides>.fromOpaque(overridesPointer).takeUnretainedValue()
    guard APSKAppKitButtonFactory.supports(overrides) else {
        let hosted = ButtonFacade.makeReactiveButton(label: label, overrides: overrides, actionToken: actionToken, outState: outState)
        return Unmanaged.passRetained(hosted).toOpaque()
    }
    let (view, state) = APSKAppKitButtonFactory.make(label: label, overrides: overrides, actionToken: actionToken)
    outState?.pointee = Unmanaged.passRetained(state).toOpaque()
    return Unmanaged.passRetained(view).toOpaque()
}
#endif
