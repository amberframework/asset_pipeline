// AppKitExpressiveSlider — the expressive slider (effect survey row 62, the
// Material 3 Expressive slider) a `UI::Slider` with
// `style: UI::SliderStyle::Expressive` mounts on macOS. The default slider
// stays SwiftUI's (SliderFacade.swift).
//
// The slider draws itself with Core Animation layers: a 16-point active
// track from the start to 6 points before the handle (radius 8 on its outer
// end, 2 on its inner end), a 4 × 44 handle with radius 2, a 6-point gap,
// and the inactive track after it (radius 2 inner, 8 outer) with a 4-point
// stop dot near its far end.
//
// - Press: the handle narrows from 4 to 2 points on `spring-interactive`;
//   the release brings it back on `ease-out` over `duration-fast`.
// - Drag: the handle and both tracks follow the pointer one to one. Their
//   frames are set with implicit animations off, so nothing curves.
// - Release onto a step: the handle and tracks snap on `spring-snappy`.
// - Error (the action failed after a release): the handle and tracks
//   spring back to the value from before the drag on `spring-smooth`, held
//   to the `duration-slow` window, and the active track takes the error
//   color until the next change; the message shows under the slider.
// - Reduce Motion: the press narrow, the snap and the revert become their
//   end state plus the 100 ms cross-fade (design guide section 1.6).
//
// Every timing arrives from Crystal's motion tokens
// (`APSKExpressiveSliderMotion`); the view's frame never changes, only layer
// geometry inside it, and every animation runs on the render server.

#if os(macOS)
import AppKit
import Foundation
import QuartzCore

/// A spring as Crystal's motion tokens give it: a response in seconds and a
/// damping fraction (1 is critically damped).
public struct APSKSliderSpring: Equatable {
    public let response: Double
    public let dampingFraction: Double

    public init(response: Double, dampingFraction: Double) {
        self.response = response
        self.dampingFraction = dampingFraction
    }

    init(_ token: APSKMotionSpring) {
        self.init(response: token.response, dampingFraction: token.dampingFraction)
    }
}

/// The expressive slider's timings, passed from Crystal (`UI::Motion`).
public struct APSKExpressiveSliderMotion: Equatable {
    /// The press narrow (`spring-interactive`).
    public var pressIn: APSKSliderSpring
    /// The snap onto a step (`spring-snappy`).
    public var snap: APSKSliderSpring
    /// The revert after a failure (`spring-smooth`).
    public var revert: APSKSliderSpring
    /// The release widening and the error color (`duration-fast`).
    public var releaseSeconds: Double
    /// The window the revert is held to (`duration-slow`).
    public var revertWindowSeconds: Double
    /// The Reduce Motion cross-fade (`duration-reduced-motion`).
    public var reducedMotionSeconds: Double
    /// The release widening and the error color's curve (`ease-out`).
    public var easeOut: APSKMotionCurve = AssetPipelineMotion.easeOut
    /// The disabled fade's curve (`ease-standard`).
    public var easeStandard: APSKMotionCurve = AssetPipelineMotion.easeStandard

    /// The Swift copy of the motion tokens, for a slider made without
    /// Crystal (tests and previews).
    public static let tokens = APSKExpressiveSliderMotion(
        pressIn: APSKSliderSpring(AssetPipelineMotion.springInteractive),
        snap: APSKSliderSpring(AssetPipelineMotion.springSnappy),
        revert: APSKSliderSpring(AssetPipelineMotion.springSmooth),
        releaseSeconds: AssetPipelineMotion.durationFast,
        revertWindowSeconds: AssetPipelineMotion.durationSlow,
        reducedMotionSeconds: APSKEffectEnvironment.reducedMotionCrossFadeDuration)
}

/// How the slider moves to a value Crystal or the person set.
enum APSKSliderMotion {
    /// Jumps to the value (the app set it).
    case none
    /// Snaps onto the value on `spring-snappy`.
    case snap
    /// Springs back after a failure on `spring-smooth`, in the
    /// `duration-slow` window.
    case revert
}

/// The expressive slider: a layer-drawn `NSControl`, 44 points tall.
final class APSKExpressiveSlider: NSControl {
    static let defaultWidth: CGFloat = 200
    static let height: CGFloat = 44
    static let trackHeight: CGFloat = 16
    static let handleWidth: CGFloat = 4
    static let pressedHandleWidth: CGFloat = 2
    static let handleRadius: CGFloat = 2
    static let gap: CGFloat = 6
    static let outerRadius: CGFloat = 8
    static let innerRadius: CGFloat = 2
    static let stopDotSize: CGFloat = 4
    /// The stop dot's center sits this far from the track's far end.
    static let stopDotInset: CGFloat = 8
    static let disabledOpacity: Float = 0.5
    /// The handle layer's `name`, so tests and the lane can find it and
    /// read where it is drawn (its presentation layer).
    static let handleLayerName = "apsk.expressive-slider.handle"

    weak var effectStates: APSKEffectStateObservers?
    var motion: APSKExpressiveSliderMotion
    /// Whether Reduce Motion is on now; read at each change.
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }

    let minimum: Double
    let maximum: Double
    /// The step a release snaps onto; 0 for a continuous slider.
    let step: Double
    private(set) var value: Double
    /// The value when the press began; a release that ends elsewhere sends
    /// the action.
    private(set) var valueBeforeDrag: Double
    private(set) var isPressedDown = false
    private(set) var showsError = false

    /// Holds the tracks and the handle; the Reduce Motion cross-fade and the
    /// disabled opacity go on it.
    let contentLayer = CALayer()
    let activeTrack = CAShapeLayer()
    let inactiveTrack = CAShapeLayer()
    let stopDot = CALayer()
    /// The handle; its bounds are centered on its position, so its width
    /// can spring while its center stays put.
    let handleLayer = CALayer()

    private weak var storedTarget: AnyObject?
    private var storedAction: Selector?
    private var storedIsEnabled = true
    private var storedRefusesFirstResponder = false

    init(value: Double, minimum: Double, maximum: Double, step: Double, motion: APSKExpressiveSliderMotion = .tokens) {
        self.minimum = minimum
        self.maximum = max(maximum, minimum)
        self.step = max(step, 0)
        self.motion = motion
        let clamped = min(max(value, minimum), max(maximum, minimum))
        self.value = clamped
        self.valueBeforeDrag = clamped
        super.init(frame: NSRect(x: 0, y: 0, width: Self.defaultWidth, height: Self.height))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        focusRingType = .exterior
        for layer in [contentLayer, activeTrack, inactiveTrack, stopDot, handleLayer] as [CALayer] {
            APSKEffectLayers.disableImplicitAnimations(on: layer)
        }
        handleLayer.name = Self.handleLayerName
        handleLayer.cornerRadius = Self.handleRadius
        stopDot.cornerRadius = Self.stopDotSize / 2
        contentLayer.addSublayer(activeTrack)
        contentLayer.addSublayer(inactiveTrack)
        contentLayer.addSublayer(stopDot)
        contentLayer.addSublayer(handleLayer)
        layer?.addSublayer(contentLayer)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        show(width: .none, place: .none)
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.defaultWidth, height: Self.height) }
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

    /// A disabled slider draws at half opacity, faded over `duration-fast`.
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
                fade.duration = motion.releaseSeconds
                fade.timingFunction = motion.easeStandard.timingFunction
                contentLayer.add(fade, forKey: "opacity")
            }
        }
    }

    // MARK: - Geometry

    /// Where *value* sits between the ends, 0 to 1.
    func fraction(of value: Double) -> CGFloat {
        guard maximum > minimum else { return 0 }
        return CGFloat((value - minimum) / (maximum - minimum))
    }

    /// The handle's center for *value*: the handle's own half width in from
    /// each end, so it never leaves the control.
    func handleCenterX(for value: Double) -> CGFloat {
        let inset = Self.handleWidth / 2
        return inset + fraction(of: value) * max(bounds.width - Self.handleWidth, 0)
    }

    /// The value under the x coordinate *x* (unstepped: the drag follows the
    /// pointer one to one).
    func value(atX x: CGFloat) -> Double {
        let inset = Self.handleWidth / 2
        let usable = max(bounds.width - Self.handleWidth, 1)
        let fraction = min(max((x - inset) / usable, 0), 1)
        return minimum + Double(fraction) * (maximum - minimum)
    }

    /// *value* moved onto the nearest step, inside the range.
    func stepped(_ value: Double) -> Double {
        let clamped = min(max(value, minimum), maximum)
        guard step > 0 else { return clamped }
        let snapped = minimum + ((clamped - minimum) / step).rounded() * step
        return min(max(snapped, minimum), maximum)
    }

    private var trackTop: CGFloat { (bounds.height - Self.trackHeight) / 2 }

    /// The active track's frame for a handle centered at *centerX*.
    func activeFrame(centerX: CGFloat) -> CGRect {
        let end = max(centerX - Self.handleWidth / 2 - Self.gap, 0)
        return CGRect(x: 0, y: trackTop, width: end, height: Self.trackHeight)
    }

    /// The inactive track's frame for a handle centered at *centerX*.
    func inactiveFrame(centerX: CGFloat) -> CGRect {
        let start = min(centerX + Self.handleWidth / 2 + Self.gap, bounds.width)
        return CGRect(x: start, y: trackTop, width: bounds.width - start, height: Self.trackHeight)
    }

    /// A rectangle with the *leading* radius on its left corners and the
    /// *trailing* radius on its right ones. Every corner is always an arc
    /// (radii are clamped above zero), so two paths have the same elements
    /// and Core Animation can spring between them.
    static func trackPath(_ rect: CGRect, leading: CGFloat, trailing: CGFloat) -> CGPath {
        let width = max(rect.width, 0.02)
        let box = CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
        let limit = min(width, box.height) / 2
        let left = max(min(leading, limit), 0.01)
        let right = max(min(trailing, limit), 0.01)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: box.minX + left, y: box.minY))
        path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.minY), tangent2End: CGPoint(x: box.maxX, y: box.maxY), radius: right)
        path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.maxY), tangent2End: CGPoint(x: box.minX, y: box.maxY), radius: right)
        path.addArc(tangent1End: CGPoint(x: box.minX, y: box.maxY), tangent2End: CGPoint(x: box.minX, y: box.minY), radius: left)
        path.addArc(tangent1End: CGPoint(x: box.minX, y: box.minY), tangent2End: CGPoint(x: box.maxX, y: box.minY), radius: left)
        path.closeSubpath()
        return path
    }

    /// The handle's width for the current press.
    var handleWidthNow: CGFloat { isPressedDown ? Self.pressedHandleWidth : Self.handleWidth }

    override func layout() {
        super.layout()
        withoutActions { contentLayer.frame = bounds }
        show(width: .none, place: .none)
    }

    // MARK: - Colors

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func updateLayer() {
        applyColors()
    }

    private struct Palette {
        let active: CGColor
        let inactive: CGColor
        let handle: CGColor
        let stopDot: CGColor
    }

    private func palette() -> Palette {
        var result: Palette?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor
            result = Palette(active: (showsError ? NSColor.systemRed : accent).cgColor,
                             inactive: accent.withAlphaComponent(0.24).cgColor,
                             handle: accent.cgColor,
                             stopDot: accent.cgColor)
        }
        return result!
    }

    private func applyColors() {
        let colors = palette()
        withoutActions {
            activeTrack.fillColor = colors.active
            inactiveTrack.fillColor = colors.inactive
            handleLayer.backgroundColor = colors.handle
            stopDot.backgroundColor = colors.stopDot
        }
    }

    /// The active track takes the error color (or gives it up), faded over
    /// `duration-fast`.
    func setShowsError(_ shows: Bool) {
        guard shows != showsError else { return }
        showsError = shows
        let from = (activeTrack.presentation() ?? activeTrack).fillColor
        applyColors()
        guard window != nil, let from else { return }
        let fade = CABasicAnimation(keyPath: "fillColor")
        fade.fromValue = from
        fade.toValue = activeTrack.fillColor
        fade.duration = motion.releaseSeconds
        fade.timingFunction = motion.easeOut.timingFunction
        activeTrack.add(fade, forKey: "fillColor")
    }

    // MARK: - Showing a state

    /// How the handle's width moves.
    enum WidthMotion {
        case none, pressIn, release
    }

    /// How the handle and tracks move to the value.
    enum PlaceMotion {
        /// Straight there, with no curve (a drag, or the first look).
        case none, snap, revert
    }

    /// The animation keys the place motions use.
    static let placeKeys = ["position", "path"]

    /// Moves the layers to the current value and press. The model values are
    /// set first with implicit animations off; the explicit animations start
    /// from what is on screen now (the presentation layer), so an
    /// interrupted move continues from where it is.
    private func show(width widthMotion: WidthMotion, place placeMotion: PlaceMotion) {
        let centerX = handleCenterX(for: value)
        let active = activeFrame(centerX: centerX)
        let inactive = inactiveFrame(centerX: centerX)
        let activePath = Self.trackPath(active, leading: Self.outerRadius, trailing: Self.innerRadius)
        let inactivePath = Self.trackPath(inactive, leading: Self.innerRadius, trailing: Self.outerRadius)
        let handleBounds = CGRect(x: -handleWidthNow / 2, y: -Self.height / 2, width: handleWidthNow, height: Self.height)
        let position = CGPoint(x: centerX, y: bounds.height / 2)

        let shownHandle = handleLayer.presentation() ?? handleLayer
        let fromBounds = shownHandle.bounds
        let fromPosition = shownHandle.position
        let fromActivePath = (activeTrack.presentation() ?? activeTrack).path
        let fromInactivePath = (inactiveTrack.presentation() ?? inactiveTrack).path

        withoutActions {
            activeTrack.frame = bounds
            inactiveTrack.frame = bounds
            activeTrack.path = activePath
            inactiveTrack.path = inactivePath
            handleLayer.bounds = handleBounds
            handleLayer.position = position
            stopDot.frame = CGRect(x: bounds.width - Self.stopDotInset - Self.stopDotSize / 2,
                                   y: (bounds.height - Self.stopDotSize) / 2,
                                   width: Self.stopDotSize, height: Self.stopDotSize)
            // The dot shows while the inactive track reaches it.
            stopDot.opacity = inactive.width >= Self.stopDotInset + Self.stopDotSize ? 1 : 0
        }

        if placeMotion == .none {
            // One to one: nothing curves the handle or the tracks.
            handleLayer.removeAnimation(forKey: "position")
            activeTrack.removeAnimation(forKey: "path")
            inactiveTrack.removeAnimation(forKey: "path")
        }
        if widthMotion == .none && placeMotion == .none { return }
        if reducesMotion() {
            // The end state, revealed by one cross-fade over the slider.
            for layer in [handleLayer, activeTrack, inactiveTrack] as [CALayer] {
                for key in ["bounds", "position", "path"] { layer.removeAnimation(forKey: key) }
            }
            let fade = APSKEffectEnvironment.reducedMotionCrossFade()
            fade.duration = motion.reducedMotionSeconds
            contentLayer.add(fade, forKey: kCATransition)
            return
        }

        switch widthMotion {
        case .none: break
        case .pressIn:
            addSpring(on: handleLayer, "bounds", from: NSValue(rect: fromBounds), to: NSValue(rect: handleBounds),
                      spring: motion.pressIn, window: nil)
        case .release:
            let widen = CABasicAnimation(keyPath: "bounds")
            widen.fromValue = NSValue(rect: fromBounds)
            widen.toValue = NSValue(rect: handleBounds)
            widen.duration = motion.releaseSeconds
            widen.timingFunction = motion.easeOut.timingFunction
            handleLayer.add(widen, forKey: "bounds")
        }

        let spring: APSKSliderSpring
        let window: Double?
        switch placeMotion {
        case .none: return
        case .snap:
            spring = motion.snap
            window = nil
        case .revert:
            spring = motion.revert
            // Held to the duration-slow window: the person sees at least
            // 300 ms of motion and it ends within 500 ms (section 1.3).
            window = motion.revertWindowSeconds
        }
        addSpring(on: handleLayer, "position", from: NSValue(point: fromPosition), to: NSValue(point: position),
                  spring: spring, window: window)
        if let fromActivePath {
            addSpring(on: activeTrack, "path", from: fromActivePath, to: activePath, spring: spring, window: window)
        }
        if let fromInactivePath {
            addSpring(on: inactiveTrack, "path", from: fromInactivePath, to: inactivePath, spring: spring, window: window)
        }
    }

    private func addSpring(on layer: CALayer, _ keyPath: String, from: Any, to: Any,
                           spring: APSKSliderSpring, window: Double?) {
        let animation = APSKEffectSpring.animation(keyPath: keyPath, response: spring.response,
                                                   dampingFraction: spring.dampingFraction)
        animation.fromValue = from
        animation.toValue = to
        if let window, animation.duration > window {
            // The whole spring, played faster so it settles inside the
            // window: no jump at the end (the duration stays the spring's
            // settling time; the speed fits it to the window).
            animation.speed = Float(animation.duration / window)
        }
        layer.add(animation, forKey: keyPath)
    }

    private func withoutActions(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    /// Shows *newValue* with *motion*, without sending the action (Crystal
    /// set it, or the view put a refused change back).
    func setValue(_ newValue: Double, motion placeMotion: APSKSliderMotion) {
        let target = min(max(newValue, minimum), maximum)
        let changed = target != value
        value = target
        if changed { NSAccessibility.post(element: self, notification: .valueChanged) }
        switch placeMotion {
        case .none: show(width: .none, place: .none)
        case .snap: show(width: .none, place: .snap)
        case .revert: show(width: .none, place: .revert)
        }
    }

    // MARK: - The person's input

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Press-in: the handle jumps under the pointer and narrows on
    /// `spring-interactive`, in this event's own transaction.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        beginPress(atX: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isPressedDown else { return }
        drag(toX: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseUp(with event: NSEvent) {
        guard isPressedDown else { return }
        endPress(sendsAction: true)
    }

    /// The press at *x*: the handle follows the pointer there and narrows.
    func beginPress(atX x: CGFloat) {
        isPressedDown = true
        valueBeforeDrag = value
        effectStates?.setPressed(true)
        value = value(atX: x)
        show(width: .pressIn, place: .none)
    }

    /// The drag to *x*: the handle and both tracks follow one to one.
    func drag(toX x: CGFloat) {
        value = value(atX: x)
        show(width: .none, place: .none)
    }

    /// The release: the handle widens again, snaps onto the nearest step on
    /// `spring-snappy`, and the action is sent once when the value moved.
    func endPress(sendsAction: Bool) {
        isPressedDown = false
        effectStates?.setPressed(false)
        let snapped = stepped(value)
        let snaps = snapped != value
        value = snapped
        show(width: .release, place: snaps ? .snap : .none)
        guard sendsAction, value != valueBeforeDrag else { return }
        NSAccessibility.post(element: self, notification: .valueChanged)
        sendAction(action, to: target)
    }

    /// Ends a press without a release (the slider was disabled mid-drag):
    /// the value from before the drag comes back, snapping there, and no
    /// action is sent.
    func cancelPress() {
        isPressedDown = false
        effectStates?.setPressed(false)
        value = valueBeforeDrag
        show(width: .release, place: .snap)
    }

    /// One keyboard or accessibility step: the handle snaps to the next
    /// value and the action is sent.
    func moveByOneStep(_ direction: Double) {
        guard isEnabled else { return }
        let increment = step > 0 ? step : (maximum - minimum) / 100
        let next = stepped(value + direction * increment)
        guard next != value else { return }
        valueBeforeDrag = value
        value = next
        show(width: .none, place: .snap)
        NSAccessibility.post(element: self, notification: .valueChanged)
        sendAction(action, to: target)
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .rightArrow?, .upArrow?: moveByOneStep(1)
        case .leftArrow?, .downArrow?: moveByOneStep(-1)
        default: super.keyDown(with: event)
        }
    }

    // MARK: - Focus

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

    /// The handle's resting rectangle: the system focus ring goes around it.
    var handleRestFrame: NSRect {
        let centerX = handleCenterX(for: value)
        return NSRect(x: centerX - Self.handleWidth / 2, y: (bounds.height - Self.height) / 2,
                      width: Self.handleWidth, height: Self.height)
    }

    override var focusRingMaskBounds: NSRect { handleRestFrame }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: handleRestFrame, xRadius: Self.handleRadius, yRadius: Self.handleRadius).fill()
    }

    // MARK: - Accessibility

    override func accessibilityValue() -> Any? { NSNumber(value: value) }
    override func accessibilityMinValue() -> Any? { NSNumber(value: minimum) }
    override func accessibilityMaxValue() -> Any? { NSNumber(value: maximum) }

    override func accessibilityPerformIncrement() -> Bool {
        moveByOneStep(1)
        return isEnabled
    }

    override func accessibilityPerformDecrement() -> Bool {
        moveByOneStep(-1)
        return isEnabled
    }
}

/// The view an expressive slider mounts as: an optional label before the
/// slider, the spinner slot after it while it runs actions, and the error
/// line under it (the same `APSKAppKitActionLook` the toggle uses).
final class APSKExpressiveSliderView: NSView {
    static let labelSpacing: CGFloat = 8
    static let spinnerSlot: CGFloat = 16
    static let spinnerSpacing: CGFloat = 6

    let slider: APSKExpressiveSlider
    let label: NSTextField?
    let look: APSKAppKitActionLook
    let name: String
    var actionToken: UInt64 = 0
    /// Whether Reduce Motion is on (the platform setting, or the effects'
    /// override). The slider reads it at each change.
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }
    /// The value Crystal last set, or the person's last release.
    private(set) var value: Double
    /// Set when a failure lands: the next value Crystal sets is the old one
    /// put back, which springs.
    private var revertIsPending = false
    /// A value Crystal set while the action was pending or busy: shown when
    /// the outcome lands.
    private var valueAwaitingOutcome: Double? = nil
    private var shownPhase: APSKActionPhaseKind = .idle

    init(slider: APSKExpressiveSlider, label: String, look: APSKAppKitActionLook, name: String) {
        self.slider = slider
        self.label = label.isEmpty ? nil : NSTextField(labelWithString: label)
        self.look = look
        self.name = name
        self.value = slider.value
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        if let field = self.label {
            field.setAccessibilityElement(false)
            addSubview(field)
        }
        slider.translatesAutoresizingMaskIntoConstraints = true
        addSubview(slider)
        setAccessibilityElement(false)
        slider.reducesMotion = { [weak self] in self?.reducesMotion() ?? APSKEffectEnvironment.isReduceMotionOn }
        slider.target = self
        slider.action = #selector(released(_:))
        look.onPartsMade = { [weak self] in self?.addPhaseParts() }
        if look.hasParts { addPhaseParts() }
        look.onChange = { [weak self] in self?.showPhase() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// A move into or out of a row changes the room kept for the error line.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        invalidateIntrinsicContentSize()
    }

    private func addPhaseParts() {
        addSubview(look.spinner)
        addSubview(look.errorLine)
        needsLayout = true
    }

    private func labelSize(_ field: NSTextField) -> NSSize {
        let cell = field.cell?.cellSize ?? field.intrinsicContentSize
        return NSSize(width: ceil(cell.width), height: ceil(cell.height))
    }

    private var rowSize: NSSize {
        var width = APSKExpressiveSlider.defaultWidth
        var height = APSKExpressiveSlider.height
        if let field = label {
            let size = labelSize(field)
            width += size.width + Self.labelSpacing
            height = max(height, size.height)
        }
        if look.runsActions { width += Self.spinnerSpacing + Self.spinnerSlot }
        return NSSize(width: width, height: height)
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
            x = size.width + Self.labelSpacing
        }
        let sliderHeight = APSKExpressiveSlider.height
        slider.frame = NSRect(x: x, y: (row.height - sliderHeight) / 2, width: APSKExpressiveSlider.defaultWidth, height: sliderHeight)
        guard look.hasParts else { return }
        x += APSKExpressiveSlider.defaultWidth + Self.spinnerSpacing
        let slot = Self.spinnerSlot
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

    private func showEnabled() {
        let isEnabled = !isDisabledByScreen && !look.isBusy
        slider.isEnabled = isEnabled
        label?.textColor = isEnabled ? .labelColor : .disabledControlTextColor
    }

    /// Sets the shown value without calling Crystal. After a failed action
    /// (Crystal puts the old value back) the slider springs back.
    func setValueProgrammatically(_ newValue: Double) {
        if look.phase == .pending || look.phase == .busy {
            valueAwaitingOutcome = newValue
            return
        }
        valueAwaitingOutcome = nil
        value = newValue
        let reverts = revertIsPending
        revertIsPending = false
        guard slider.value != newValue else { return }
        if reverts && window != nil {
            look.actionPhase.effectStates.sendRevert()
            slider.setValue(newValue, motion: .revert)
        } else {
            slider.setValue(newValue, motion: .none)
        }
    }

    /// The person let go (or stepped with the keyboard). A pending or busy
    /// action puts the change back.
    @objc func released(_ sender: Any?) {
        let newValue = slider.value
        guard look.actionPhase.begin() else {
            slider.setValue(value, motion: .snap)
            return
        }
        value = newValue
        CallbackBridge.fire(token: actionToken, value: newValue)
    }

    /// Commits *newValue* as a release would: the slider snaps there and the
    /// action runs once. Returns 1 when it committed, -1 when the slider
    /// refused it (disabled, the same value, or an action still running).
    func commitAsRelease(_ newValue: Double) -> Int32 {
        guard slider.isEnabled, look.phase != .pending, look.phase != .busy else { return -1 }
        let target = slider.stepped(newValue)
        guard target != slider.value else { return -1 }
        slider.setValue(target, motion: .snap)
        released(nil)
        return 1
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
        slider.setShowsError(look.phase == .error)
        if !name.isEmpty { slider.setAccessibilityLabel(look.isBusy ? "\(name), busy" : name) }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }
}

/// The expressive slider's reactive state: the action phase, and the value
/// setter Crystal's patch and outcome call.
@objc(APSKExpressiveSliderState)
public final class APSKExpressiveSliderState: NSObject, APSKActionPhaseCarrier, APSKSliderValueCarrier {
    public let actionPhase = APSKActionPhaseState()
    weak var view: APSKExpressiveSliderView?

    public func apskSetSliderValueProgrammatically(_ value: Double) {
        view?.setValueProgrammatically(value)
    }
}

enum APSKExpressiveSliderFactory {
    static func make(value: Double, minimum: Double, maximum: Double, step: Double, label: String, name: String,
                     isDisabled: Bool, actionToken: UInt64,
                     motion: APSKExpressiveSliderMotion) -> (APSKExpressiveSliderView, APSKExpressiveSliderState) {
        let state = APSKExpressiveSliderState()
        let slider = APSKExpressiveSlider(value: value, minimum: minimum, maximum: maximum, step: step, motion: motion)
        slider.effectStates = state.actionPhase.effectStates
        let view = APSKExpressiveSliderView(slider: slider, label: label, look: APSKAppKitActionLook(state.actionPhase), name: name)
        view.actionToken = actionToken
        if !name.isEmpty { slider.setAccessibilityLabel(name) }
        view.isDisabledByScreen = isDisabled
        state.view = view
        return (view, state)
    }
}

// MARK: - C entry points

/// Builds the expressive slider for a `UI::Slider` with the expressive
/// style. Springs are a response and a damping fraction, times in seconds,
/// all from Crystal's motion tokens. Writes a +1 retained state through
/// `outState` and returns a +1 retained view.
@_cdecl("apsk_make_expressive_slider")
public func apskMakeExpressiveSlider(
    _ value: Double, _ minimum: Double, _ maximum: Double, _ step: Double,
    _ cLabel: UnsafePointer<CChar>?, _ cName: UnsafePointer<CChar>?, _ isDisabled: Int32, _ actionToken: UInt64,
    _ pressInResponse: Double, _ pressInDampingFraction: Double,
    _ snapResponse: Double, _ snapDampingFraction: Double,
    _ revertResponse: Double, _ revertDampingFraction: Double,
    _ releaseSeconds: Double, _ revertWindowSeconds: Double, _ reducedMotionSeconds: Double,
    _ easeOutX1: Double, _ easeOutY1: Double, _ easeOutX2: Double, _ easeOutY2: Double,
    _ easeStandardX1: Double, _ easeStandardY1: Double, _ easeStandardX2: Double, _ easeStandardY2: Double,
    _ outState: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> UnsafeMutableRawPointer {
    let label = cLabel.map { String(cString: $0) } ?? ""
    let name = cName.map { String(cString: $0) } ?? label
    var motion = APSKExpressiveSliderMotion(
        pressIn: APSKSliderSpring(response: pressInResponse, dampingFraction: pressInDampingFraction),
        snap: APSKSliderSpring(response: snapResponse, dampingFraction: snapDampingFraction),
        revert: APSKSliderSpring(response: revertResponse, dampingFraction: revertDampingFraction),
        releaseSeconds: releaseSeconds, revertWindowSeconds: revertWindowSeconds,
        reducedMotionSeconds: reducedMotionSeconds)
    motion.easeOut = APSKMotionCurve(x1: easeOutX1, y1: easeOutY1, x2: easeOutX2, y2: easeOutY2)
    motion.easeStandard = APSKMotionCurve(x1: easeStandardX1, y1: easeStandardY1, x2: easeStandardX2, y2: easeStandardY2)
    let (view, state) = APSKExpressiveSliderFactory.make(value: value, minimum: minimum, maximum: maximum, step: step,
                                                        label: label, name: name.isEmpty ? label : name,
                                                        isDisabled: isDisabled != 0, actionToken: actionToken, motion: motion)
    outState?.pointee = Unmanaged.passRetained(state).toOpaque()
    return Unmanaged.passRetained(view).toOpaque()
}

private func apskExpressiveSliderView(_ pointer: UnsafeMutableRawPointer) -> APSKExpressiveSliderView? {
    Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue() as? APSKExpressiveSliderView
}

/// Commits *value* on the mounted expressive slider *viewPointer* as a
/// release would (the lane's drive): an `APSKDriveStatus` raw value, 1 when
/// it committed, -1 when the slider refused it, 0 for another kind of view.
/// Main thread only.
@_cdecl("apsk_expressive_slider_commit")
public func apskExpressiveSliderCommit(_ viewPointer: UnsafeMutableRawPointer, _ value: Double) -> Int32 {
    guard let view = apskExpressiveSliderView(viewPointer) else { return 0 }
    return view.commitAsRelease(value)
}

/// The slider's value, or NaN for another kind of view. Main thread only.
@_cdecl("apsk_expressive_slider_value")
public func apskExpressiveSliderValue(_ viewPointer: UnsafeMutableRawPointer) -> Double {
    apskExpressiveSliderView(viewPointer)?.slider.value ?? .nan
}

/// The handle's width (its model value: 4 at rest, 2 while pressed), or -1
/// for another kind of view. Main thread only.
@_cdecl("apsk_expressive_slider_handle_width")
public func apskExpressiveSliderHandleWidth(_ viewPointer: UnsafeMutableRawPointer) -> Double {
    guard let view = apskExpressiveSliderView(viewPointer) else { return -1 }
    return Double(view.slider.handleLayer.bounds.width)
}

/// The handle's center x in the slider (its model value: where it ends), or
/// -1 for another kind of view. Main thread only.
@_cdecl("apsk_expressive_slider_handle_model_x")
public func apskExpressiveSliderHandleModelX(_ viewPointer: UnsafeMutableRawPointer) -> Double {
    guard let view = apskExpressiveSliderView(viewPointer) else { return -1 }
    return Double(view.slider.handleLayer.position.x)
}

/// The handle's center x as drawn now (its presentation layer, which
/// differs from the model while it springs), or -1 for another kind of
/// view. Main thread only.
@_cdecl("apsk_expressive_slider_handle_presented_x")
public func apskExpressiveSliderHandlePresentedX(_ viewPointer: UnsafeMutableRawPointer) -> Double {
    guard let view = apskExpressiveSliderView(viewPointer) else { return -1 }
    let handle = view.slider.handleLayer
    return Double((handle.presentation() ?? handle).position.x)
}
#endif
