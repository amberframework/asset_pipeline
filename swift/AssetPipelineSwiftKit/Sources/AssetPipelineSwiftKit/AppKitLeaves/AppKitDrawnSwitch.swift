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
// - disabled: each track color at half its alpha (macOS 26: a quarter while
//   on); the knob stays as it is.
// - macOS 26 only: in dark mode the knob is white at 85 %.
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
    /// macOS 26 draws a disabled switch that is on at a quarter of each
    /// track color's alpha (macOS 27: half, as off).
    static let macOS26OnDisabledAlphaScale: CGFloat = 0.25
    /// macOS 26 draws the knob in dark mode as white at 85 % (macOS 27:
    /// opaque white), so the track tints it.
    static let macOS26DarkKnobAlpha: CGFloat = 0.85
    /// Whether this Mac draws macOS 26's switch (read once).
    static let drawsMacOS26Look = !ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    /// The lifted knob's lens shows what is under it at this scale.
    static let lensScale: CGFloat = 0.7
    static let knobShadowAlpha: CGFloat = 0.1
    /// The thumb layer's `name`, for test harnesses.
    static let knobLayerName = "apsk.drawn-switch.knob"

    weak var effectStates: APSKEffectStateObservers?
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }
    /// Whether the app is active (a seam for tests, whose runner is often not).
    var isAppActive: () -> Bool = { NSApplication.shared.isActive }
    /// The on-track color; nil (the toggle always leaves it nil) uses the system accent.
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
    /// The knob's wide soft shadow (shadow only, from its path).
    let knobShadowLayer = CALayer()
    /// The white knob with its tight shadow.
    let knobLayer = CALayer()

    /// The press look's layers, made at the first press: a list of switches
    /// then commits four layers per switch while it scrolls, not seven.
    private struct PressLayers {
        /// The extra fill a press lays over the track.
        let fill = CALayer()
        /// The lens the lifted knob becomes: the window's background with a
        /// thin rim.
        let rim = CALayer()
        /// The track as the lens shows it, at `lensScale` around the lens's
        /// center. A layer of its own above the rim, not inside it: a layer
        /// inside the clipping rim kept showing its earlier color and place
        /// on screen after a press (drawn-switch-evidence, lens check).
        let track = CALayer()
    }

    private var madePressLayers: PressLayers?

    /// Whether the press look's layers exist yet.
    var hasPressLayers: Bool { madePressLayers != nil }
    var pressFillLayer: CALayer { pressLayers().fill }
    var lensRimLayer: CALayer { pressLayers().rim }
    var lensTrackLayer: CALayer { pressLayers().track }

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
        for layer in [contentLayer, trackLayer, knobShadowLayer, knobLayer] { Self.takeNoImplicitActions(layer) }
        trackLayer.cornerCurve = .circular
        knobShadowLayer.shadowOpacity = 1
        knobShadowLayer.shadowRadius = 12
        knobShadowLayer.shadowOffset = CGSize(width: 0, height: 3)
        knobLayer.name = Self.knobLayerName
        knobLayer.shadowOpacity = 1
        knobLayer.shadowRadius = 2
        knobLayer.shadowOffset = CGSize(width: 0, height: 1)
        for layer in [trackLayer, knobShadowLayer, knobLayer] { contentLayer.addSublayer(layer) }
        layer?.addSublayer(contentLayer)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilitySubrole(.switch)
        layoutLayers()
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The press look's layers, made and placed on first use, drawn clear.
    private func pressLayers() -> PressLayers {
        if let madePressLayers { return madePressLayers }
        let made = PressLayers()
        for layer in [made.fill, made.rim, made.track] { Self.takeNoImplicitActions(layer) }
        made.fill.opacity = 0
        made.rim.borderWidth = 1
        made.rim.opacity = 0
        made.track.opacity = 0
        withoutActions {
            contentLayer.insertSublayer(made.fill, above: trackLayer)
            contentLayer.addSublayer(made.rim)
            contentLayer.addSublayer(made.track)
        }
        madePressLayers = made
        withoutActions {
            let track = trackFrame
            made.fill.frame = track
            made.fill.cornerRadius = track.height / 2
            placeKnob()
        }
        applyColors(force: true)
        return made
    }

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

    /// The bounds and direction the layers were last placed for: a layout
    /// pass that changes neither (a row moving in a scrolled list) leaves
    /// the layers as they are.
    private var placedFor: (bounds: CGRect, direction: NSUserInterfaceLayoutDirection)?

    override func layout() {
        super.layout()
        if let placedFor, placedFor.bounds == bounds, placedFor.direction == userInterfaceLayoutDirection { return }
        layoutLayers()
    }

    private func layoutLayers() {
        placedFor = (bounds, userInterfaceLayoutDirection)
        withoutActions {
            contentLayer.frame = bounds
            let track = trackFrame
            trackLayer.frame = track
            trackLayer.cornerRadius = track.height / 2
            if let press = madePressLayers {
                press.fill.frame = track
                press.fill.cornerRadius = track.height / 2
            }
            placeKnob()
        }
    }

    /// Where the lens's track copy sits for a knob at *knobCenter*: the
    /// track's middle, pulled toward the knob to `lensScale`.
    private func lensTrackCenter(knobCenter center: CGPoint) -> CGPoint {
        let track = trackFrame
        return CGPoint(x: center.x + (track.midX - center.x) * Self.lensScale,
                       y: center.y + (track.midY - center.y) * Self.lensScale)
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
        var moving = [knobShadowLayer, knobLayer]
        if let press = madePressLayers {
            press.track.bounds = CGRect(x: 0, y: 0, width: track.width * scale, height: track.height * scale)
            press.track.cornerRadius = track.height * scale / 2
            press.track.position = lensTrackCenter(knobCenter: center)
            moving.append(press.rim)
        }
        for layer in moving {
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

    /// The window whose active look the switch follows.
    private weak var observedWindow: NSWindow?

    /// Follows the window's active look: an inactive window shows the on
    /// track without the accent, as the system switch does.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // A row moved within the same window keeps its observers.
        guard window !== observedWindow || window == nil else {
            applyColors()
            return
        }
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers = []
        observedWindow = window
        guard let window else { return }
        let names: [(NSNotification.Name, AnyObject?)] = [
            (NSWindow.didBecomeMainNotification, window), (NSWindow.didResignMainNotification, window),
            (NSWindow.didBecomeKeyNotification, window), (NSWindow.didResignKeyNotification, window),
            (NSApplication.didBecomeActiveNotification, NSApplication.shared), (NSApplication.didResignActiveNotification, NSApplication.shared),
            // The person picked another accent color: the color cache has no
            // input for it, so the colors are set again.
            (NSColor.systemColorsDidChangeNotification, nil),
        ]
        windowObservers = names.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
                self?.applyColors(force: note.name == NSColor.systemColorsDidChangeNotification)
            }
        }
        applyColors()
    }

    /// Whether the window shows active controls (key or main, in the
    /// active app); a switch outside a window draws active.
    var showsActiveLook: Bool {
        guard let window else { return true }
        return isAppActive() && (window.isMainWindow || window.isKeyWindow)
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
            let scale = isEnabled ? 1 : Self.disabledAlphaScale(isOn: isOn, macOS26: Self.drawsMacOS26Look)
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

    /// The share of each track color's alpha a disabled switch keeps.
    static func disabledAlphaScale(isOn: Bool, macOS26: Bool) -> CGFloat {
        isOn && macOS26 ? macOS26OnDisabledAlphaScale : disabledAlphaScale
    }

    /// The knob's white at rest (clear while it is lifted into the lens).
    static func knobAlpha(isDark: Bool, macOS26: Bool) -> CGFloat {
        isDark && macOS26 ? macOS26DarkKnobAlpha : 1
    }

    private func knobColor(lifted: Bool) -> CGColor {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor.white.withAlphaComponent(lifted ? 0 : Self.knobAlpha(isDark: isDark, macOS26: Self.drawsMacOS26Look)).cgColor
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

    /// What the colors were last set for; colors are set again only when
    /// one of these changes (a row mounted again in the same look).
    private struct ColorKey: Equatable {
        let appearance: NSAppearance.Name?
        let isOn: Bool
        let isEnabled: Bool
        let showsActiveLook: Bool
        let tint: NSColor?
        let hasPressLayers: Bool
    }

    private var colorsSetFor: ColorKey?

    private func applyColors(force: Bool = false) {
        let key = ColorKey(appearance: effectiveAppearance.name, isOn: isOn, isEnabled: isEnabled,
                           showsActiveLook: showsActiveLook, tint: tintColor, hasPressLayers: madePressLayers != nil)
        guard force || key != colorsSetFor else { return }
        colorsSetFor = key
        let colors = palette()
        withoutActions {
            trackLayer.backgroundColor = colors.track
            knobLayer.backgroundColor = knobColor(lifted: isPressedDown)
            knobLayer.shadowColor = colors.shadow
            knobShadowLayer.shadowColor = colors.shadow
            if let press = madePressLayers {
                press.fill.backgroundColor = colors.pressFill
                press.rim.borderColor = colors.lensRim
                press.rim.backgroundColor = colors.lensBackground
                press.track.backgroundColor = colors.lensTrack
            }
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
        let white = knobColor(lifted: lifted)
        let liftedOpacity: Float = lifted ? 1 : 0
        // The press layers are made at the first press; until then a value
        // change moves the track and knob alone.
        let press = lifted ? pressLayers() : madePressLayers
        // What each press layer shows now, read before the model values change.
        let shownOpacity: [ObjectIdentifier: Float] = Dictionary(uniqueKeysWithValues: (press.map { [$0.rim, $0.fill, $0.track] } ?? []).map {
            (ObjectIdentifier($0), ($0.presentation() ?? $0).opacity)
        })
        let colors = palette()

        withoutActions {
            placeKnob()
            trackLayer.backgroundColor = colors.track
            knobLayer.backgroundColor = white
            if let press {
                press.track.backgroundColor = colors.lensTrack
                press.rim.opacity = liftedOpacity
                press.fill.opacity = liftedOpacity
                press.track.opacity = liftedOpacity
            }
        }
        let moving = [knobShadowLayer, knobLayer] + (press.map { [$0.rim] } ?? [])
        let fills = [trackLayer] + (press.map { [$0.fill, $0.track] } ?? [])
        if transition == .jump || transition == .drag {
            if transition == .jump {
                for layer in moving + fills { layer.removeAllAnimations() }
            } else {
                for layer in moving + (press.map { [$0.track] } ?? []) { layer.removeAnimation(forKey: "position") }
            }
            return
        }
        if reducesMotion() {
            for layer in moving + fills { layer.removeAllAnimations() }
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
        if let press {
            // The track copy moves with the lens, and grows with it on a lift.
            let to = press.track.position
            let from = lensTrackCenter(knobCenter: fromPosition)
            if from != to {
                addSpring(on: press.track, "position", from: NSValue(point: from), to: NSValue(point: to), spring, held)
            }
            let grow = fromBounds.width / max(press.rim.bounds.width, 1)
            if lifted && abs(grow - 1) > 0.01 {
                addSpring(on: press.track, "transform.scale", from: grow, to: 1.0, spring, held)
            } else if !lifted {
                // A release ends the lift's growth; the copy fades at full size.
                press.track.removeAnimation(forKey: "transform.scale")
            }
        }
        knobShadowLayer.removeAnimation(forKey: "shadowPath")
        addFade(on: knobLayer, "backgroundColor", from: fromWhite, to: white)
        addFade(on: trackLayer, "backgroundColor", from: fromTrack, to: colors.track)
        // The lens shows at once on a press (the pressed state is instant;
        // its size still springs), ending a release's fade still running,
        // and fades out on release. Inside it, as in the system lens, the
        // knob's white gives way to the track over the fast duration.
        if lifted, let press {
            for layer in [press.rim, press.fill] { layer.removeAnimation(forKey: "opacity") }
            let shown = shownOpacity[ObjectIdentifier(press.track)] ?? 0
            press.track.removeAnimation(forKey: "opacity")
            if shown < 1 {
                let fadeIn = CABasicAnimation(keyPath: "opacity")
                fadeIn.fromValue = shown
                fadeIn.toValue = 1
                fadeIn.duration = AssetPipelineMotion.durationFast
                fadeIn.timingFunction = CAMediaTimingFunction(name: .linear)
                press.track.add(fadeIn, forKey: "opacity")
            }
        }
        for layer in press.map({ [$0.rim, $0.fill, $0.track] }) ?? [] where !lifted {
            let to = layer.opacity
            // Each layer fades from what it shows, so a track still fading in
            // goes out from there.
            guard let from = shownOpacity[ObjectIdentifier(layer)], from != to else { continue }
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

    /// Runs *body*, whose layer changes start no implicit animation: every
    /// layer of the switch answers no action for any key. No explicit
    /// CATransaction: begun outside the run loop's implicit transaction (a
    /// patch of a mounted screen), its commit went to the render server once
    /// per switch, about 0.3 ms each (rerender row, apply p95 1.2 -> 13 ms).
    private func withoutActions(_ body: () -> Void) {
        body()
    }

    /// Answers no action for any key, so a layer change shows at once and
    /// only the explicit animations this switch adds move.
    private final class NoImplicitActions: NSObject, CALayerDelegate {
        func action(for layer: CALayer, forKey event: String) -> CAAction? { NSNull() }
    }

    private static let noImplicitActions = NoImplicitActions()

    private static func takeNoImplicitActions(_ layer: CALayer) {
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        layer.delegate = noImplicitActions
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
