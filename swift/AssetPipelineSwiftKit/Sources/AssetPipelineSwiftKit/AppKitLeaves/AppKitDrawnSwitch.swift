// AppKitDrawnSwitch — the switch a `UI::Toggle` mounts on macOS by default:
// the macOS 26 / 27 system switch's look, drawn with Core Animation layers.
//
// On macOS 26 and 27 `NSSwitch` is a SwiftUI-hosted control whose host
// lays out again on every scroll step (visible-rows-evidence, session 4:
// about ten switch hosts per step, the stalls and stretches of the scroll
// rows). This switch draws the same look from plain layers that nothing
// marks for layout or display while it scrolls.
//
// The look is copied from the system switch's own layer tree, read on
// macOS 26.5 and 27.2 (drawn-switch-evidence/discovery):
//
// - a 54 × 24 capsule track. Off it is the fill color (black at 9.8 % in
//   light, white at 9.8 % in dark). On it is the accent, the fill over it,
//   and the accent at 75 % over both; in an inactive window it is the fill
//   with 4.7 % more of the fill's color over it.
// - a white 32 × 20 capsule knob, 2 points inside the track, with two black
//   shadows at 10 %: radius 12, 3 points down, and radius 2, 1 point down.
// - pressed: the track takes the fill once more, and the knob lifts into a
//   50 × 31 clear lens around the same center (the knob's white fades out
//   and a thin rim draws the lens), so the track shows through it.
// - disabled: each track color at half its alpha; the knob stays as it is.
// - no hover look; the keyboard focus ring follows the track.
//
// Every move runs on the render server (no timer, no per-frame callback);
// the view's frame never changes. Under Reduce Motion a change shows its end
// state with the 100 ms cross-fade (design guide section 1.6).

#if os(macOS)
import AppKit
import Foundation
import QuartzCore

/// The system-look switch: a layer-drawn `NSControl`, 54 × 24 points.
final class APSKDrawnSwitch: NSControl {
    static let trackSize = NSSize(width: 54, height: 24)
    static let knobSize = NSSize(width: 32, height: 20)
    static let knobInset: CGFloat = 2
    static let liftedKnobSize = NSSize(width: 50, height: 31)
    static let fillAlpha: CGFloat = 0.098
    static let inactiveOnAlpha: CGFloat = 0.047
    static let accentOverAlpha: CGFloat = 0.75
    /// A disabled switch draws each track color at half its alpha.
    static let disabledAlphaScale: CGFloat = 0.5
    /// The lifted knob's lens shows what is under it at this scale.
    static let lensScale: CGFloat = 0.7
    static let knobShadowAlpha: CGFloat = 0.1
    /// The thumb layer's `name`, for test harnesses.
    static let knobLayerName = "apsk.drawn-switch.knob"

    weak var effectStates: APSKEffectStateObservers?
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }
    /// The on-track color; nil uses the system accent. A brand accent sets it.
    var tintColor: NSColor? {
        didSet { applyColors() }
    }

    private(set) var isOn: Bool
    /// The mouse went down on the switch and has not come up yet.
    private(set) var isPressedDown = false
    /// Where the knob's center sits while the person drags it; nil when
    /// the knob rests.
    private var draggedKnobCenterX: CGFloat?
    private var mouseDownX: CGFloat = 0

    /// Holds every layer; the Reduce Motion cross-fade goes on it.
    let contentLayer = CALayer()
    /// The track: one opaque or translucent color, so its look is one fill.
    let trackLayer = CALayer()
    /// The extra fill a press lays over the track.
    let pressFillLayer = CALayer()
    /// The knob's wide soft shadow (shadow only, from its path).
    let knobShadowLayer = CALayer()
    /// The white knob with its tight shadow.
    let knobLayer = CALayer()
    /// The lens the lifted knob becomes: the window's background with a
    /// thin rim, showing the track at `lensScale` (lensTrackLayer).
    let lensRimLayer = CALayer()
    let lensTrackLayer = CALayer()

    private weak var storedTarget: AnyObject?
    private var storedAction: Selector?
    private var storedIsEnabled = true
    private var storedRefusesFirstResponder = false
    private var windowObservers: [NSObjectProtocol] = []

    init(isOn: Bool = false) {
        self.isOn = isOn
        super.init(frame: NSRect(origin: .zero, size: Self.trackSize))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        focusRingType = .exterior
        let layers = [contentLayer, trackLayer, pressFillLayer, knobShadowLayer, knobLayer, lensRimLayer, lensTrackLayer]
        for layer in layers { APSKEffectLayers.disableImplicitAnimations(on: layer) }
        trackLayer.cornerCurve = .circular
        pressFillLayer.opacity = 0
        knobShadowLayer.shadowOpacity = 1
        knobShadowLayer.shadowRadius = 12
        knobShadowLayer.shadowOffset = CGSize(width: 0, height: 3)
        knobLayer.name = Self.knobLayerName
        knobLayer.shadowOpacity = 1
        knobLayer.shadowRadius = 2
        knobLayer.shadowOffset = CGSize(width: 0, height: 1)
        lensRimLayer.borderWidth = 1
        lensRimLayer.opacity = 0
        lensRimLayer.masksToBounds = true
        lensRimLayer.addSublayer(lensTrackLayer)
        for layer in [trackLayer, pressFillLayer, knobShadowLayer, knobLayer, lensRimLayer] {
            contentLayer.addSublayer(layer)
        }
        layer?.addSublayer(contentLayer)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilitySubrole(.switch)
        layoutLayers()
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
    }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.trackSize }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}

    override var target: AnyObject? {
        get { storedTarget }
        set { storedTarget = newValue }
    }

    override var action: Selector? {
        get { storedAction }
        set { storedAction = newValue }
    }

    override var refusesFirstResponder: Bool {
        get { storedRefusesFirstResponder }
        set { storedRefusesFirstResponder = newValue }
    }

    /// A disabled switch draws its track at half opacity, as the system's.
    override var isEnabled: Bool {
        get { storedIsEnabled }
        set {
            guard newValue != storedIsEnabled else { return }
            storedIsEnabled = newValue
            if !newValue && isPressedDown { endPress(flips: false) }
            applyColors()
        }
    }

    // MARK: - Geometry

    var trackFrame: CGRect {
        CGRect(x: (bounds.width - Self.trackSize.width) / 2, y: (bounds.height - Self.trackSize.height) / 2,
               width: Self.trackSize.width, height: Self.trackSize.height)
    }

    /// The knob's resting center for the current value (mirrored for a
    /// right-to-left layout).
    var restingKnobCenter: CGPoint {
        let track = trackFrame
        let travel = Self.knobInset + Self.knobSize.width / 2
        let trailing = isOn != (userInterfaceLayoutDirection == .rightToLeft)
        return CGPoint(x: trailing ? track.maxX - travel : track.minX + travel, y: track.midY)
    }

    private var knobCenter: CGPoint {
        guard let x = draggedKnobCenterX else { return restingKnobCenter }
        return CGPoint(x: x, y: trackFrame.midY)
    }

    private var knobSize: NSSize { isPressedDown ? Self.liftedKnobSize : Self.knobSize }

    override func layout() {
        super.layout()
        layoutLayers()
    }

    private func layoutLayers() {
        withoutActions {
            contentLayer.frame = bounds
            let track = trackFrame
            trackLayer.frame = track
            trackLayer.cornerRadius = track.height / 2
            pressFillLayer.frame = track
            pressFillLayer.cornerRadius = track.height / 2
            placeKnob()
        }
    }

    /// Sets the knob layers' model geometry for the current value and press.
    private func placeKnob() {
        let size = knobSize
        // Centered on the layer's origin, so a size change keeps the center
        // and the lens's track copy in place.
        let bounds = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let center = knobCenter
        let track = trackFrame
        let scale = Self.lensScale
        lensTrackLayer.bounds = CGRect(x: 0, y: 0, width: track.width * scale, height: track.height * scale)
        lensTrackLayer.cornerRadius = track.height * scale / 2
        lensTrackLayer.position = CGPoint(x: (track.midX - center.x) * scale, y: (track.midY - center.y) * scale)
        for layer in [knobShadowLayer, knobLayer, lensRimLayer] {
            layer.bounds = bounds
            layer.position = center
            layer.cornerRadius = size.height / 2
        }
        knobShadowLayer.shadowPath = CGPath(roundedRect: bounds, cornerWidth: size.height / 2,
                                            cornerHeight: size.height / 2, transform: nil)
        knobLayer.shadowPath = knobShadowLayer.shadowPath
    }

    // MARK: - Colors

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    /// Follows the window's active look: an inactive window shows the on
    /// track without the accent, as the system switch does.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers = []
        guard let window else { return }
        let names: [(NSNotification.Name, AnyObject?)] = [
            (NSWindow.didBecomeMainNotification, window), (NSWindow.didResignMainNotification, window),
            (NSWindow.didBecomeKeyNotification, window), (NSWindow.didResignKeyNotification, window),
            (NSApplication.didBecomeActiveNotification, NSApplication.shared), (NSApplication.didResignActiveNotification, NSApplication.shared),
        ]
        windowObservers = names.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                self?.applyColors()
            }
        }
        applyColors()
    }

    /// Whether the window shows active controls (key or main, in the
    /// active app); a switch outside a window draws active.
    var showsActiveLook: Bool {
        guard let window else { return true }
        return NSApplication.shared.isActive && (window.isMainWindow || window.isKeyWindow)
    }

    private struct Palette {
        let track: CGColor
        let pressFill: CGColor
        let lensTrack: CGColor
        let lensBackground: CGColor
        let lensRim: CGColor
        let shadow: CGColor
    }

    private func palette() -> Palette {
        var result: Palette?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let base: NSColor = isDark ? .white : .black
            let fill = base.withAlphaComponent(Self.fillAlpha)
            // Disabled, every track color draws at half its alpha, as the
            // system's track layers each take half opacity.
            let scale = isEnabled ? 1 : Self.disabledAlphaScale
            func faded(_ color: NSColor) -> NSColor { color.withAlphaComponent(color.alphaComponent * scale) }
            let track: NSColor
            if !isOn {
                track = faded(fill)
            } else if showsActiveLook {
                let accent = (tintColor ?? NSColor.controlAccentColor).usingColorSpace(.sRGB) ?? .systemBlue
                track = Self.composite([accent, fill, accent.withAlphaComponent(Self.accentOverAlpha)].map(faded))
            } else {
                track = Self.composite([fill, base.withAlphaComponent(Self.inactiveOnAlpha)].map(faded))
            }
            let background = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) ?? .white
            let lensTrack = Self.composite([background, track, fill])
            let rim = isDark ? NSColor.black.withAlphaComponent(0.55) : NSColor.black.withAlphaComponent(0.25)
            result = Palette(track: track.cgColor, pressFill: fill.cgColor, lensTrack: lensTrack.cgColor,
                             lensBackground: background.cgColor, lensRim: rim.cgColor,
                             shadow: NSColor.black.withAlphaComponent(Self.knobShadowAlpha).cgColor)
        }
        return result!
    }

    /// Lays *colors* over one another, first at the bottom, as the system
    /// switch stacks its track layers.
    static func composite(_ colors: [NSColor]) -> NSColor {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        for color in colors {
            let srgb = color.usingColorSpace(.sRGB) ?? color
            let a = srgb.alphaComponent
            let outAlpha = a + alpha * (1 - a)
            guard outAlpha > 0 else { continue }
            red = (srgb.redComponent * a + red * alpha * (1 - a)) / outAlpha
            green = (srgb.greenComponent * a + green * alpha * (1 - a)) / outAlpha
            blue = (srgb.blueComponent * a + blue * alpha * (1 - a)) / outAlpha
            alpha = outAlpha
        }
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    private func applyColors() {
        let colors = palette()
        withoutActions {
            trackLayer.backgroundColor = colors.track
            pressFillLayer.backgroundColor = colors.pressFill
            knobLayer.backgroundColor = NSColor.white.cgColor
            knobLayer.shadowColor = colors.shadow
            knobShadowLayer.shadowColor = colors.shadow
            lensRimLayer.borderColor = colors.lensRim
            lensRimLayer.backgroundColor = colors.lensBackground
            lensTrackLayer.backgroundColor = colors.lensTrack
        }
    }

    // MARK: - Showing a state

    private enum Transition {
        case jump, pressIn, release, drag
    }

    /// Moves the layers to the current value and press. Model values are set
    /// first with implicit animations off; explicit animations start from
    /// what is on screen (the presentation layer), so an interrupted move
    /// continues from where it is.
    private func show(_ transition: Transition, revert: Bool = false) {
        let shownKnob = knobLayer.presentation() ?? knobLayer
        let fromBounds = shownKnob.bounds
        let fromPosition = shownKnob.position
        let fromRadius = shownKnob.cornerRadius
        let fromTrack = (trackLayer.presentation() ?? trackLayer).backgroundColor
        let fromWhite = (knobLayer.presentation() ?? knobLayer).backgroundColor
        let lifted = isPressedDown
        let white = NSColor.white.withAlphaComponent(lifted ? 0 : 1).cgColor
        let liftedOpacity: Float = lifted ? 1 : 0
        let fromLift = (lensRimLayer.presentation() ?? lensRimLayer).opacity
        let colors = palette()

        withoutActions {
            placeKnob()
            trackLayer.backgroundColor = colors.track
            lensTrackLayer.backgroundColor = colors.lensTrack
            knobLayer.backgroundColor = white
            lensRimLayer.opacity = liftedOpacity
            pressFillLayer.opacity = liftedOpacity
        }
        let moving = [knobShadowLayer, knobLayer, lensRimLayer]
        lensTrackLayer.removeAllAnimations()
        if transition == .jump || transition == .drag {
            if transition == .jump {
                for layer in moving + [trackLayer, pressFillLayer] { layer.removeAllAnimations() }
            } else {
                for layer in moving { layer.removeAnimation(forKey: "position") }
            }
            return
        }
        if reducesMotion() {
            for layer in moving + [trackLayer, pressFillLayer] { layer.removeAllAnimations() }
            contentLayer.add(APSKEffectEnvironment.reducedMotionCrossFade(), forKey: kCATransition)
            return
        }
        var spring = transition == .pressIn ? AssetPipelineMotion.springInteractive : AssetPipelineMotion.springSnappy
        var held: CFTimeInterval?
        if revert {
            spring = AssetPipelineMotion.springSmooth
            held = AssetPipelineMotion.durationSlow
        }
        for layer in moving {
            addSpring(on: layer, "bounds", from: NSValue(rect: fromBounds), to: NSValue(rect: layer.bounds), spring, held)
            addSpring(on: layer, "cornerRadius", from: fromRadius, to: layer.cornerRadius, spring, held)
            if fromPosition != layer.position {
                addSpring(on: layer, "position", from: NSValue(point: fromPosition), to: NSValue(point: layer.position), spring, held)
            }
        }
        knobShadowLayer.removeAnimation(forKey: "shadowPath")
        addFade(on: knobLayer, "backgroundColor", from: fromWhite, to: white)
        addFade(on: trackLayer, "backgroundColor", from: fromTrack, to: colors.track)
        for layer in [lensRimLayer, pressFillLayer] {
            let to = layer.opacity
            let from = fromLift
            guard from != to else { continue }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = from
            fade.toValue = to
            fade.duration = AssetPipelineMotion.durationFast
            fade.timingFunction = AssetPipelineMotion.easeOut.timingFunction
            layer.add(fade, forKey: "opacity")
        }
    }

    private func addSpring(on layer: CALayer, _ keyPath: String, from: Any, to: Any,
                           _ spring: APSKMotionSpring, _ duration: CFTimeInterval?) {
        let animation = APSKEffectSpring.animation(keyPath: keyPath, response: spring.response,
                                                   dampingFraction: spring.dampingFraction)
        animation.fromValue = from
        animation.toValue = to
        if let duration { animation.duration = duration }
        layer.add(animation, forKey: keyPath)
    }

    private func addFade(on layer: CALayer, _ keyPath: String, from: CGColor?, to: CGColor) {
        guard let from, from != to else { return }
        let fade = CABasicAnimation(keyPath: keyPath)
        fade.fromValue = from
        fade.toValue = to
        fade.duration = AssetPipelineMotion.durationFast
        fade.timingFunction = AssetPipelineMotion.easeOut.timingFunction
        layer.add(fade, forKey: keyPath)
    }

    private func withoutActions(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    // MARK: - The person's input

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Press-in: the knob lifts into its lens where it is.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressedDown = true
        draggedKnobCenterX = nil
        mouseDownX = convert(event.locationInWindow, from: nil).x
        effectStates?.setPressed(true)
        show(.pressIn)
    }

    /// The lifted knob follows the pointer along the track, as the system
    /// switch's does, once the pointer has moved a few points.
    override func mouseDragged(with event: NSEvent) {
        guard isPressedDown else { return }
        let x = convert(event.locationInWindow, from: nil).x
        guard draggedKnobCenterX != nil || abs(x - mouseDownX) > 3 else { return }
        let track = trackFrame
        let travel = Self.knobInset + Self.knobSize.width / 2
        let resting = restingKnobCenter.x
        draggedKnobCenterX = min(max(resting + (x - mouseDownX), track.minX + travel), track.maxX - travel)
        show(.drag)
    }

    /// A click flips the switch; a drag leaves it on the side the knob is
    /// nearer; a click that ends outside the switch leaves it as it was.
    override func mouseUp(with event: NSEvent) {
        guard isPressedDown else { return }
        if let draggedX = draggedKnobCenterX {
            let endsOn = (draggedX > trackFrame.midX) != (userInterfaceLayoutDirection == .rightToLeft)
            endPress(flips: endsOn != isOn)
        } else {
            endPress(flips: bounds.contains(convert(event.locationInWindow, from: nil)))
        }
    }

    private func endPress(flips: Bool) {
        isPressedDown = false
        draggedKnobCenterX = nil
        effectStates?.setPressed(false)
        if flips {
            flipAndSendAction()
        } else {
            show(.release)
        }
    }

    /// Space flips the switch and sends the action.
    override func keyDown(with event: NSEvent) {
        if isEnabled, event.charactersIgnoringModifiers == " " {
            flipAndSendAction()
        } else {
            super.keyDown(with: event)
        }
    }

    func flipAndSendAction() {
        isOn.toggle()
        show(.release)
        NSAccessibility.post(element: self, notification: .valueChanged)
        sendAction(action, to: target)
    }

    // MARK: - Focus

    /// Focusable under full keyboard access, as the system switch is.
    override var acceptsFirstResponder: Bool {
        isEnabled && !refusesFirstResponder && NSApplication.shared.isFullKeyboardAccessEnabled
    }

    override var canBecomeKeyView: Bool { acceptsFirstResponder && !isHiddenOrHasHiddenAncestor }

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

    override var focusRingMaskBounds: NSRect { trackFrame }

    override func drawFocusRingMask() {
        let track = trackFrame
        NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2).fill()
    }

    // MARK: - Accessibility

    override func accessibilityValue() -> Any? { NSNumber(value: isOn ? 1 : 0) }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        flipAndSendAction()
        return true
    }
}

extension APSKDrawnSwitch: APSKSwitchControl {
    var isShownOn: Bool { isOn }

    func setSwitchState(_ newValue: Bool, motion: APSKSwitchMotion, reducesMotion: Bool) {
        let changed = newValue != isOn
        isOn = newValue
        if changed { NSAccessibility.post(element: self, notification: .valueChanged) }
        let saved = self.reducesMotion
        self.reducesMotion = { reducesMotion }
        defer { self.reducesMotion = saved }
        switch motion {
        case .none: show(.jump)
        case .flip: show(.release)
        case .revert: show(.release, revert: true)
        }
    }
}
#endif
