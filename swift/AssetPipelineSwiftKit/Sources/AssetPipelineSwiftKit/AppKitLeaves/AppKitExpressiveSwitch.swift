// AppKitExpressiveSwitch — the expressive switch (effect survey row 47, the
// Material 3 switch) a `UI::Toggle` with `style: :expressive` mounts on
// macOS. The default switch stays AppKit's `NSSwitch` (AppKitToggle.swift).
//
// The switch draws itself with Core Animation layers: a 52 × 32 capsule
// track and a round thumb that holds a check mark. Off, the track is an
// outline and the thumb is small (16) at the leading end; on, the track
// fills with the accent color and the thumb is white and larger (24) at
// the trailing end, with the check mark inside. While pressed the thumb
// grows to 28 where it is, and it always stays visible (design guide
// section 2.2).
//
// Every move runs on the render server: springs and curves from the motion
// tokens (`AssetPipelineMotion`), no timer and no per-frame callback. The
// view's frame never changes; only layer geometry inside it moves. Under
// Reduce Motion every move becomes the end state plus the 100 ms
// cross-fade (section 1.6).
//
// This control is ours, not a system control subclass, so it handles
// `mouseDown` and `mouseUp` itself (the macOS 26 blocking-tracking-loop
// issue in AppKitButton.swift concerns system controls).

#if os(macOS)
import AppKit
import Foundation
import QuartzCore

/// How a switch moves to a new value.
enum APSKSwitchMotion {
    /// Jumps to the value, with no animation (the app set it).
    case none
    /// The person flipped it: the thumb slides with `spring-snappy`.
    case flip
    /// A failed action puts the old value back: the thumb slides back on
    /// `spring-smooth`, held to the `duration-slow` window.
    case revert
}

/// The switch a toggle view mounts, whichever control draws it (AppKit's
/// `NSSwitch` or the expressive switch), so the error well, the revert,
/// the busy slot, the error line and the effect hooks treat both alike.
protocol APSKSwitchControl: NSControl {
    /// The value the switch shows now.
    var isShownOn: Bool { get }
    /// Shows *isOn* with *motion*; with *reducesMotion*, any motion becomes
    /// the end state plus the Reduce Motion cross-fade.
    func setSwitchState(_ isOn: Bool, motion: APSKSwitchMotion, reducesMotion: Bool)
}

/// The expressive switch: a layer-drawn `NSControl`, 52 × 32 points.
final class APSKExpressiveSwitch: NSControl {
    /// The track's size, which is also the control's intrinsic size.
    static let trackSize = NSSize(width: 52, height: 32)
    static let trackOutlineWidth: CGFloat = 2
    static let offThumbSize: CGFloat = 16
    static let onThumbSize: CGFloat = 24
    static let pressedThumbSize: CGFloat = 28
    /// The thumb's center sits this far from the track's end it rests at.
    static let thumbInset: CGFloat = 16
    static let checkLineWidth: CGFloat = 1.75
    static let disabledOpacity: Float = 0.5

    weak var effectStates: APSKEffectStateObservers?
    /// Whether Reduce Motion is on now; read at each change. The toggle
    /// view points it at its own setting, so one seam drives both.
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }

    private(set) var isOn: Bool
    /// The mouse went down on the switch and has not come up yet.
    private(set) var isPressedDown = false

    /// Holds the track and the thumb; the Reduce Motion cross-fade and the
    /// disabled opacity go on it, so they cover the whole switch.
    let contentLayer = CALayer()
    let trackLayer = CALayer()
    /// The thumb. Its bounds are centered on its own origin, so its size
    /// can spring while its center (and the check mark at that origin)
    /// stays put.
    let thumbLayer = CALayer()
    /// The thumb layer's `name`.
    static let thumbLayerName = "apsk.expressive-switch.thumb"
    let checkLayer = CAShapeLayer()

    // NSControl keeps these in its cell, and this control has no cell, so
    // it keeps them itself.
    private weak var storedTarget: AnyObject?
    private var storedAction: Selector?
    private var storedIsEnabled = true
    private var storedRefusesFirstResponder = false

    init(isOn: Bool = false) {
        self.isOn = isOn
        super.init(frame: NSRect(origin: .zero, size: Self.trackSize))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        focusRingType = .exterior
        for layer in [contentLayer, trackLayer, thumbLayer, checkLayer] as [CALayer] {
            APSKEffectLayers.disableImplicitAnimations(on: layer)
        }
        trackLayer.borderWidth = Self.trackOutlineWidth
        trackLayer.cornerCurve = .continuous
        checkLayer.path = Self.checkPath()
        checkLayer.fillColor = nil
        checkLayer.lineWidth = Self.checkLineWidth
        checkLayer.lineCap = .round
        checkLayer.lineJoin = .round
        checkLayer.position = .zero
        thumbLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        // Named so a test harness can read where the thumb is drawn (its
        // presentation layer) while it moves.
        thumbLayer.name = APSKExpressiveSwitch.thumbLayerName
        thumbLayer.addSublayer(checkLayer)
        contentLayer.addSublayer(trackLayer)
        contentLayer.addSublayer(thumbLayer)
        layer?.addSublayer(contentLayer)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilitySubrole(.switch)
        layoutLayers()
        show(.jump)
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.trackSize }
    override var wantsUpdateLayer: Bool { true }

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

    /// A disabled switch draws at half opacity, cross-faded with
    /// `ease-standard` over `duration-fast` (section 1.3, enable or
    /// disable).
    override var isEnabled: Bool {
        get { storedIsEnabled }
        set {
            guard newValue != storedIsEnabled else { return }
            storedIsEnabled = newValue
            if !newValue && isPressedDown { cancelPress() }
            let opacity: Float = newValue ? 1 : Self.disabledOpacity
            let from = (contentLayer.presentation() ?? contentLayer).opacity
            withoutActions { contentLayer.opacity = opacity }
            if window != nil {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = from
                fade.toValue = opacity
                fade.duration = AssetPipelineMotion.durationFast
                fade.timingFunction = AssetPipelineMotion.easeStandard.timingFunction
                contentLayer.add(fade, forKey: "opacity")
            }
        }
    }

    // MARK: - Geometry

    /// The track's frame: the 52 × 32 capsule, centered in the bounds.
    var trackFrame: CGRect {
        CGRect(x: (bounds.width - Self.trackSize.width) / 2, y: (bounds.height - Self.trackSize.height) / 2,
               width: Self.trackSize.width, height: Self.trackSize.height)
    }

    /// The thumb's size for the current value and press.
    var thumbSize: CGFloat {
        if isPressedDown { return Self.pressedThumbSize }
        return isOn ? Self.onThumbSize : Self.offThumbSize
    }

    /// The thumb's center for the current value: 16 from the leading edge
    /// while off, 16 from the trailing edge while on (mirrored for a
    /// right-to-left layout).
    var thumbCenter: CGPoint {
        let track = trackFrame
        let trailing = isOn != (userInterfaceLayoutDirection == .rightToLeft)
        let x = trailing ? track.maxX - Self.thumbInset : track.minX + Self.thumbInset
        return CGPoint(x: x, y: track.midY)
    }

    /// A check mark about 10 points wide, centered on the origin; y grows
    /// downward, as in the flipped view.
    static func checkPath() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -4.5, y: 0.25))
        path.addLine(to: CGPoint(x: -1.5, y: 3.25))
        path.addLine(to: CGPoint(x: 4.5, y: -3.25))
        return path
    }

    override func layout() {
        super.layout()
        layoutLayers()
    }

    /// Places the content and track at once (the view's frame never
    /// animates), and the thumb at its resting place when nothing moves it.
    private func layoutLayers() {
        withoutActions {
            contentLayer.frame = bounds
            trackLayer.frame = trackFrame
            trackLayer.cornerRadius = trackFrame.height / 2
            if thumbLayer.animation(forKey: "position") == nil { thumbLayer.position = thumbCenter }
        }
    }

    // MARK: - Colors

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func updateLayer() {
        applyColors()
    }

    /// The colors of the current value, resolved in the view's own
    /// appearance (light or dark).
    private struct Palette {
        let trackFill: CGColor
        let trackOutline: CGColor
        let thumb: CGColor
        let check: CGColor
    }

    private func palette() -> Palette {
        var result: Palette?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor.cgColor
            if isOn {
                // The outline takes the fill color: it keeps its width (no
                // geometry change) and reads as no outline.
                result = Palette(trackFill: accent, trackOutline: accent, thumb: NSColor.white.cgColor, check: accent)
            } else {
                let secondary = NSColor.secondaryLabelColor.cgColor
                result = Palette(trackFill: NSColor.clear.cgColor, trackOutline: secondary, thumb: secondary, check: accent)
            }
        }
        return result!
    }

    /// Sets the current value's colors with no animation (an appearance
    /// change, or the first look).
    private func applyColors() {
        let colors = palette()
        withoutActions {
            trackLayer.backgroundColor = colors.trackFill
            trackLayer.borderColor = colors.trackOutline
            thumbLayer.backgroundColor = colors.thumb
            checkLayer.strokeColor = colors.check
        }
    }

    // MARK: - Showing a state

    private enum Transition {
        case jump, pressIn, release, flip, revert
    }

    /// Moves the layers to the current value and press with *transition*.
    /// The model values are set first, with implicit animations off, so the
    /// layers already hold the end state; the explicit animations start from
    /// what is on screen now (the presentation layer), so an interrupted
    /// move continues from where it is.
    private func show(_ transition: Transition) {
        let size = thumbSize
        let center = thumbCenter
        let colors = palette()
        let shownThumb = thumbLayer.presentation() ?? thumbLayer
        let shownTrack = trackLayer.presentation() ?? trackLayer
        let shownCheck = checkLayer.presentation() ?? checkLayer
        let fromBounds = shownThumb.bounds
        let fromRadius = shownThumb.cornerRadius
        let fromPosition = shownThumb.position
        let fromFill = shownTrack.backgroundColor
        let fromOutline = shownTrack.borderColor
        let fromThumbColor = shownThumb.backgroundColor
        let fromCheckOpacity = shownCheck.opacity
        let checkOpacity: Float = isOn ? 1 : 0

        withoutActions {
            thumbLayer.bounds = CGRect(x: -size / 2, y: -size / 2, width: size, height: size)
            thumbLayer.cornerRadius = size / 2
            thumbLayer.position = center
            thumbLayer.opacity = 1
            trackLayer.backgroundColor = colors.trackFill
            trackLayer.borderColor = colors.trackOutline
            thumbLayer.backgroundColor = colors.thumb
            checkLayer.strokeColor = colors.check
            checkLayer.opacity = checkOpacity
            checkLayer.strokeEnd = 1
        }

        if transition == .jump {
            for layer in [trackLayer, thumbLayer, checkLayer] as [CALayer] { layer.removeAllAnimations() }
            return
        }
        if reducesMotion() {
            // The end state, revealed by one 100 ms fade over the whole
            // switch; deadlines stay the same.
            for layer in [trackLayer, thumbLayer, checkLayer] as [CALayer] { layer.removeAllAnimations() }
            contentLayer.add(APSKEffectEnvironment.reducedMotionCrossFade(), forKey: kCATransition)
            return
        }

        let spring: APSKMotionSpring
        var heldDuration: CFTimeInterval?
        switch transition {
        case .pressIn: spring = AssetPipelineMotion.springInteractive
        case .release, .flip: spring = AssetPipelineMotion.springSnappy
        case .revert:
            spring = AssetPipelineMotion.springSmooth
            // Held to the duration-slow window: the person sees at least
            // 300 ms of motion and it ends within 500 ms (section 1.3).
            heldDuration = AssetPipelineMotion.durationSlow
        case .jump: return
        }
        addSpring(on: thumbLayer, "bounds", from: NSValue(rect: fromBounds), to: NSValue(rect: thumbLayer.bounds),
                  spring: spring, duration: heldDuration)
        addSpring(on: thumbLayer, "cornerRadius", from: fromRadius, to: thumbLayer.cornerRadius,
                  spring: spring, duration: heldDuration)
        if fromPosition != center {
            addSpring(on: thumbLayer, "position", from: NSValue(point: fromPosition), to: NSValue(point: center),
                      spring: spring, duration: heldDuration)
        }

        guard transition == .flip || transition == .revert else { return }
        addColorFade(on: trackLayer, "backgroundColor", from: fromFill, to: colors.trackFill)
        addColorFade(on: trackLayer, "borderColor", from: fromOutline, to: colors.trackOutline)
        addColorFade(on: thumbLayer, "backgroundColor", from: fromThumbColor, to: colors.thumb)
        if isOn {
            // The check mark draws in on spring-smooth.
            checkLayer.removeAnimation(forKey: "opacity")
            let smooth = AssetPipelineMotion.springSmooth
            let draw = APSKEffectSpring.animation(keyPath: "strokeEnd", response: smooth.response,
                                                  dampingFraction: smooth.dampingFraction)
            draw.fromValue = 0
            draw.toValue = 1
            checkLayer.add(draw, forKey: "strokeEnd")
        } else if fromCheckOpacity > 0 {
            checkLayer.removeAnimation(forKey: "strokeEnd")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = fromCheckOpacity
            fade.toValue = 0
            fade.duration = AssetPipelineMotion.durationFast
            fade.timingFunction = AssetPipelineMotion.easeOut.timingFunction
            checkLayer.add(fade, forKey: "opacity")
        }
    }

    /// A spring on *keyPath* from a token's response and damping fraction;
    /// *duration*, when set, holds it to a window.
    private func addSpring(on layer: CALayer, _ keyPath: String, from: Any, to: Any,
                           spring: APSKMotionSpring, duration: CFTimeInterval?) {
        let animation = APSKEffectSpring.animation(keyPath: keyPath, response: spring.response,
                                                   dampingFraction: spring.dampingFraction)
        animation.fromValue = from
        animation.toValue = to
        if let duration { animation.duration = duration }
        layer.add(animation, forKey: keyPath)
    }

    /// A color change with `ease-out` over `duration-fast`.
    private func addColorFade(on layer: CALayer, _ keyPath: String, from: CGColor?, to: CGColor) {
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

    /// Press-in: the thumb grows to 28 with `spring-interactive`, added in
    /// this event's own Core Animation transaction, so the first frame after
    /// the mouse-down already shows it.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressedDown = true
        effectStates?.setPressed(true)
        show(.pressIn)
    }

    /// The window sends the mouse-up to the view that took the mouse-down.
    /// Inside the switch it flips and sends the action; outside, the thumb
    /// goes back to its resting size with `spring-snappy`.
    override func mouseUp(with event: NSEvent) {
        guard isPressedDown else { return }
        isPressedDown = false
        effectStates?.setPressed(false)
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            flipAndSendAction()
        } else {
            show(.release)
        }
    }

    /// Ends a press without a flip (the switch was disabled mid-press).
    private func cancelPress() {
        isPressedDown = false
        effectStates?.setPressed(false)
        show(.release)
    }

    /// Space flips the switch and sends the action, as for a checkbox.
    override func keyDown(with event: NSEvent) {
        if isEnabled, event.charactersIgnoringModifiers == " " {
            flipAndSendAction()
        } else {
            super.keyDown(with: event)
        }
    }

    /// The person flipped the switch: it shows the new value at once and
    /// tells its target.
    func flipAndSendAction() {
        isOn.toggle()
        show(.flip)
        NSAccessibility.post(element: self, notification: .valueChanged)
        sendAction(action, to: target)
    }

    // MARK: - Focus

    /// Focusable under full keyboard access, as AppKit's own switch is; a
    /// click then does not take the focus from a text field.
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

    /// The system focus ring follows the track's capsule.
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

extension APSKExpressiveSwitch: APSKSwitchControl {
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
        case .flip: show(.flip)
        case .revert: show(.revert)
        }
    }
}
#endif
