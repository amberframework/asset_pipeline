// AppKitMachinedSwitch — the switch a `UI::Toggle` mounts on macOS when its
// `appearance` is a drawn one (`UI::ToggleAppearance` Pill, Rocker, Slide or
// LampPill), drawn with Core Animation layers in the toggle's own colors.
//
// - Pill: a 34 × 20 capsule track and a 16-point round knob 2 points
//   inside it; while on the track takes the on color.
// - LampPill: a 50 × 20 capsule with an 8-point lamp at its leading end that
//   takes the lamp color while on; the knob travels the trailing part.
// - Rocker: a 40 × 20 track with 6-point corners and an 18 × 16 knob marked
//   O, which takes the on color and the mark I while on.
// - Slide: a 38 × 14 track, a 4-point lamp that takes the on color while
//   on, and a 20-point square knob that rides over the track's ends.
//
// Every layer is made once at init and sized once; the control's size never
// changes. A flip moves the knob and assigns colors only; a press darkens
// the knob at once, on mouse-down, with nothing waiting on the main thread.
// Under Reduce Motion the knob jumps.

#if os(macOS)
import AppKit
import Foundation
import QuartzCore

/// The colors a machined switch draws with. A theme color arrives resolved
/// by the renderer; a system default (the accent, the separator) is
/// resolved for the switch's own appearance each time it is shown, so it
/// follows a light / dark change.
struct APSKMachinedSwitchColors {
    var track: NSColor
    var knob: NSColor
    var on: NSColor
    var lamp: NSColor
    /// An unlit lamp.
    var lampOff: NSColor = .separatorColor
}

final class APSKMachinedSwitch: NSControl {
    enum Appearance: String {
        case pill
        case rocker
        case slide
        case lampPill = "lamp_pill"
    }

    let look: Appearance
    let colors: APSKMachinedSwitchColors
    weak var effectStates: APSKEffectStateObservers?
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }

    let trackLayer = CALayer()
    let knobLayer = CALayer()
    /// The lamp of a LampPill or Slide; nil for the others.
    let lampLayer: CALayer?
    /// The I / O mark of a Rocker; nil for the others.
    let markLayer: CATextLayer?

    private(set) var isOn: Bool
    private(set) var isPressedDown = false
    /// The mouse went down on the switch and has not come up yet.
    private var isTracking = false
    private weak var storedTarget: AnyObject?
    private var storedAction: Selector?
    private var storedIsEnabled = true
    private var storedRefusesFirstResponder = false

    /// The control's size, which is the track's bounding box (a Slide's knob
    /// is taller than its track).
    static func size(for appearance: Appearance) -> NSSize {
        switch appearance {
        case .pill: return NSSize(width: 34, height: 20)
        case .lampPill: return NSSize(width: 50, height: 20)
        case .rocker: return NSSize(width: 40, height: 20)
        case .slide: return NSSize(width: 40, height: 20)
        }
    }

    static func trackFrame(for appearance: Appearance) -> CGRect {
        let size = size(for: appearance)
        switch appearance {
        case .slide: return CGRect(x: 1, y: (size.height - 14) / 2, width: 38, height: 14)
        default: return CGRect(origin: .zero, size: size)
        }
    }

    static func knobSize(for appearance: Appearance) -> CGSize {
        switch appearance {
        case .pill, .lampPill: return CGSize(width: 16, height: 16)
        case .rocker: return CGSize(width: 18, height: 16)
        case .slide: return CGSize(width: 20, height: 20)
        }
    }

    init(appearance: Appearance, colors: APSKMachinedSwitchColors, isOn: Bool) {
        self.look = appearance
        self.colors = colors
        self.isOn = isOn
        switch look {
        case .lampPill, .slide: lampLayer = CALayer()
        default: lampLayer = nil
        }
        markLayer = appearance == .rocker ? CATextLayer() : nil
        super.init(frame: NSRect(origin: .zero, size: Self.size(for: look)))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        focusRingType = .exterior
        let parts: [CALayer] = [trackLayer, knobLayer] + [lampLayer, markLayer].compactMap { $0 }
        for part in parts { APSKEffectLayers.disableImplicitAnimations(on: part) }
        layer?.addSublayer(trackLayer)
        if let lampLayer { trackLayer.addSublayer(lampLayer) }
        layer?.addSublayer(knobLayer)
        if let markLayer {
            markLayer.fontSize = 8
            markLayer.font = NSFont.monospacedSystemFont(ofSize: 8, weight: .semibold)
            markLayer.alignmentMode = .center
            knobLayer.addSublayer(markLayer)
        }
        knobLayer.shadowOpacity = 0.24
        knobLayer.shadowRadius = 1
        knobLayer.shadowOffset = CGSize(width: 0, height: 1)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilitySubrole(.switch)
        placeLayers()
        show(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.size(for: look) }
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

    /// A disabled switch draws at half opacity.
    override var isEnabled: Bool {
        get { storedIsEnabled }
        set {
            guard newValue != storedIsEnabled else { return }
            storedIsEnabled = newValue
            if !newValue { isPressedDown = false }
            show(animated: false)
        }
    }

    // MARK: - Geometry, placed once

    private func placeLayers() {
        let track = Self.trackFrame(for: look)
        trackLayer.frame = track
        switch look {
        case .pill, .lampPill: trackLayer.cornerRadius = track.height / 2
        case .rocker: trackLayer.cornerRadius = 6
        case .slide: trackLayer.cornerRadius = track.height / 2
        }
        let knob = Self.knobSize(for: look)
        knobLayer.bounds = CGRect(origin: .zero, size: knob)
        switch look {
        case .pill, .lampPill: knobLayer.cornerRadius = knob.height / 2
        case .rocker: knobLayer.cornerRadius = 3
        case .slide: knobLayer.cornerRadius = 4
        }
        if let lampLayer {
            let side: CGFloat = look == .slide ? 4 : 8
            let x: CGFloat = look == .slide ? 5 : 7
            lampLayer.frame = CGRect(x: x, y: (track.height - side) / 2, width: side, height: side)
            lampLayer.cornerRadius = side / 2
        }
        if let markLayer {
            markLayer.frame = CGRect(x: 0, y: (knob.height - 10) / 2, width: knob.width, height: 10)
        }
    }

    /// The knob's center for the current value, mirrored for a
    /// right-to-left layout.
    var knobCenter: CGPoint {
        let track = Self.trackFrame(for: look)
        let knob = Self.knobSize(for: look)
        let leadingX: CGFloat
        let trailingX: CGFloat
        switch look {
        case .pill, .rocker:
            leadingX = track.minX + 2 + knob.width / 2
            trailingX = track.maxX - 2 - knob.width / 2
        case .lampPill:
            leadingX = track.minX + 20 + knob.width / 2
            trailingX = track.maxX - 2 - knob.width / 2
        case .slide:
            leadingX = knob.width / 2
            trailingX = Self.size(for: look).width - knob.width / 2
        }
        let trailing = isOn != (userInterfaceLayoutDirection == .rightToLeft)
        return CGPoint(x: trailing ? trailingX : leadingX, y: Self.size(for: look).height / 2)
    }

    // MARK: - The look for the current state

    private func dimmed(_ color: CGColor) -> CGColor {
        isEnabled ? color : (color.copy(alpha: color.alpha * 0.5) ?? color)
    }

    /// *color* as a CGColor in this switch's appearance.
    private func resolved(_ color: NSColor) -> CGColor {
        var cgColor = color.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { cgColor = color.cgColor }
        return cgColor
    }

    /// The I / O mark draws at the window's scale.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        markLayer?.contentsScale = window?.backingScaleFactor ?? 2
    }

    /// A light / dark change gives the system colors their new values.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        show(animated: false)
    }

    /// Assigns colors and moves the knob; nothing is made or sized again.
    private func show(animated: Bool) {
        CATransaction.begin()
        let animates = animated && !reducesMotion()
        CATransaction.setDisableActions(!animates)
        if animates { CATransaction.setAnimationDuration(0.12) }
        let tracksOn = look == .pill && isOn
        trackLayer.backgroundColor = dimmed(resolved(tracksOn ? colors.on : colors.track))
        let knobsOn = look == .rocker && isOn
        var knob = knobsOn ? colors.on : colors.knob
        if isPressedDown, let darker = knob.blended(withFraction: 0.12, of: .black) {
            knob = darker
        }
        knobLayer.backgroundColor = dimmed(resolved(knob))
        if let lampLayer {
            let lit = look == .slide ? colors.on : colors.lamp
            lampLayer.backgroundColor = dimmed(resolved(isOn ? lit : colors.lampOff))
        }
        if let markLayer {
            markLayer.string = isOn ? "I" : "O"
            markLayer.foregroundColor = dimmed(NSColor.secondaryLabelColor.cgColor)
        }
        // A position change alone animates; the colors above land at once.
        if animates {
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = NSValue(point: knobLayer.position)
            move.duration = 0.12
            knobLayer.add(move, forKey: "position")
        }
        knobLayer.position = knobCenter
        CATransaction.commit()
    }

    // MARK: - The person's input

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Mouse-down shows the press at once.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isPressedDown = true
        isTracking = true
        effectStates?.setPressed(true)
        show(animated: false)
    }

    /// The press shows while the pointer is over the switch and lets go
    /// when it is dragged off, as a push button's does.
    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, isTracking else { return }
        let isInside = bounds.contains(convert(event.locationInWindow, from: nil))
        guard isInside != isPressedDown else { return }
        isPressedDown = isInside
        effectStates?.setPressed(isInside)
        show(animated: false)
    }

    /// A click that ends on the switch flips it.
    override func mouseUp(with event: NSEvent) {
        defer { isTracking = false }
        guard isTracking, isPressedDown else {
            if isTracking { show(animated: false) }
            return
        }
        isPressedDown = false
        effectStates?.setPressed(false)
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            flipAndSendAction()
        } else {
            show(animated: false)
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
        show(animated: true)
        NSAccessibility.post(element: self, notification: .valueChanged)
        sendAction(action, to: target)
    }

    override var acceptsFirstResponder: Bool {
        isEnabled && !refusesFirstResponder && NSApplication.shared.isFullKeyboardAccessEnabled
    }

    override var canBecomeKeyView: Bool { acceptsFirstResponder && !isHiddenOrHasHiddenAncestor }

    override var focusRingMaskBounds: NSRect { Self.trackFrame(for: look) }

    override func drawFocusRingMask() {
        let track = Self.trackFrame(for: look)
        NSBezierPath(roundedRect: track, xRadius: trackLayer.cornerRadius, yRadius: trackLayer.cornerRadius).fill()
    }

    override func accessibilityValue() -> Any? { NSNumber(value: isOn ? 1 : 0) }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        flipAndSendAction()
        return true
    }
}

extension APSKMachinedSwitch: APSKSwitchControl {
    var isShownOn: Bool { isOn }

    func setSwitchState(_ newValue: Bool, motion: APSKSwitchMotion, reducesMotion: Bool) {
        let changed = newValue != isOn
        isOn = newValue
        if changed { NSAccessibility.post(element: self, notification: .valueChanged) }
        let saved = self.reducesMotion
        self.reducesMotion = { reducesMotion }
        defer { self.reducesMotion = saved }
        show(animated: motion != .none)
    }
}
#endif
