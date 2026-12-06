// AppKitCheckbox — the checkbox whose check mark draws itself (survey row
// 51, the catalog's checkbox), for `UI::Toggle` with the checkbox style on
// macOS.
//
// It is still an `NSButton` checkbox: the click target, the title after
// the box, the keyboard (Space flips it), the focus ring and VoiceOver's
// "checkbox, checked" all stay AppKit's. Only the box is drawn by us, as
// layers over a clear box image of the system box's size:
//
// * the box fills with the accent color and its border takes the accent;
// * the check mark is a stroke (`APSKStrokeDraw`) that draws in on
//   `spring-smooth` within the 240 ms success window when the person
//   checks the box, and undraws over the same window when they clear it;
// * after a failed action the mark undraws within the 420 ms revert window
//   (at least 300 ms, design guide section 2.4) and the border turns red;
// * hover darkens the border, a press darkens the fill and scales the box
//   to 0.95, both in the first frame;
// * with Reduce Motion on, the mark and the fill cross-fade over 100 ms.
//
// Every motion runs on Core Animation's render server.

#if os(macOS)
import AppKit
import Foundation

/// How a checkbox's change of value moves.
enum APSKCheckboxChange {
    /// At once, with no motion (Crystal set the value).
    case jump
    /// The person checked or cleared the box: the mark draws in or out
    /// within the success window.
    case person
    /// A failed action put the old value back: the mark undraws within the
    /// revert window.
    case revert
}

final class APSKDrawnCheckbox: NSButton {
    /// The system checkbox's box, 14 points on macOS 26.
    static let boxSide: CGFloat = 14
    static let boxCornerRadius: CGFloat = 4
    static let borderWidth: CGFloat = 1.5
    static let pressedScale: CGFloat = 0.95
    /// The check mark on the 24-unit icon grid, as on the web: `M6 12.5 l4 4 L18 8`.
    static let markPoints: [CGPoint] = [CGPoint(x: 6, y: 12.5), CGPoint(x: 10, y: 16.5), CGPoint(x: 18, y: 8)]
    static let markGridWidth: CGFloat = 2.5

    let boxLayer = CALayer()
    let markLayer = CAShapeLayer()
    /// Whether Reduce Motion is on; read at each change.
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }
    /// The effects on this checkbox's layer that follow its press and
    /// focus (F2b's state hooks).
    weak var effectStates: APSKEffectStateObservers?
    private var isHovered = false
    private var isPressed = false
    var showsError = false {
        didSet { if showsError != oldValue { applyLook(fading: true) } }
    }

    init(title: String) {
        super.init(frame: .zero)
        // Built as `checkboxWithTitle:` builds it, without sizing it to fit
        // (AppKitCheckboxEntry.swift); the size is measured once.
        APSKAppKitCheckboxMetrics.configure(self, title: title)
        let clearBox = NSImage(size: NSSize(width: Self.boxSide, height: Self.boxSide))
        image = clearBox
        alternateImage = clearBox
        imagePosition = .imageLeading
        wantsLayer = true
        boxLayer.cornerRadius = Self.boxCornerRadius
        boxLayer.borderWidth = Self.borderWidth
        APSKEffectLayers.disableImplicitAnimations(on: boxLayer)
        boxLayer.actions?["backgroundColor"] = NSNull()
        boxLayer.actions?["borderColor"] = NSNull()
        boxLayer.actions?["transform"] = NSNull()
        boxLayer.actions?["opacity"] = NSNull()
        markLayer.fillColor = nil
        markLayer.lineCap = .round
        markLayer.lineJoin = .round
        markLayer.strokeEnd = 0
        APSKEffectLayers.disableImplicitAnimations(on: markLayer)
        markLayer.actions?["strokeEnd"] = NSNull()
        markLayer.actions?["strokeColor"] = NSNull()
        markLayer.actions?["lineWidth"] = NSNull()
        boxLayer.addSublayer(markLayer)
        layer?.addSublayer(boxLayer)
        applyTitleColor()
        applyLook(fading: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The box's rectangle in the button's bounds: where AppKit puts the
    /// (clear) box image.
    var boxRect: NSRect {
        let imageRect = cell?.imageRect(forBounds: bounds) ?? .zero
        let side = Self.boxSide
        return NSRect(x: imageRect.midX - side / 2, y: imageRect.midY - side / 2, width: side, height: side)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let transform = boxLayer.transform
        boxLayer.transform = CATransform3DIdentity
        boxLayer.frame = boxRect
        boxLayer.transform = transform
        markLayer.frame = boxLayer.bounds
        markLayer.path = markPath(in: boxLayer.bounds)
        markLayer.lineWidth = Self.markGridWidth * boxLayer.bounds.width / 24
        CATransaction.commit()
    }

    /// The mark's path in the box: the 24-unit grid scaled to the box, the
    /// right way up whether or not the layer's geometry is flipped.
    private func markPath(in rect: CGRect) -> CGPath {
        let scale = rect.width / 24
        let flipped = markLayer.contentsAreFlipped()
        let path = CGMutablePath()
        for (index, point) in Self.markPoints.enumerated() {
            let y = flipped ? point.y * scale : rect.height - point.y * scale
            let placed = CGPoint(x: point.x * scale, y: y)
            if index == 0 { path.move(to: placed) } else { path.addLine(to: placed) }
        }
        return path
    }

    // MARK: - Value

    /// Shows the button's current state, moving as `change` says.
    func showState(_ change: APSKCheckboxChange) {
        let isChecked = state == .on
        let reduceMotion = reducesMotion()
        switch change {
        case .jump:
            markLayer.removeAnimation(forKey: APSKStrokeDraw.animationKey)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            markLayer.strokeEnd = isChecked ? 1 : 0
            CATransaction.commit()
            applyLook(fading: false)
        case .person:
            APSKStrokeDraw.draw([markLayer], to: isChecked ? 1 : 0, timing: .checkMarkDrawIn, reduceMotion: reduceMotion)
            applyLook(fading: true)
        case .revert:
            APSKStrokeDraw.draw([markLayer], to: isChecked ? 1 : 0, timing: .checkMarkUndraw, reduceMotion: reduceMotion)
            applyLook(fading: true)
        }
    }

    override var isEnabled: Bool {
        didSet {
            applyTitleColor()
            applyLook(fading: true)
        }
    }

    override var title: String {
        didSet { applyTitleColor() }
    }

    /// The title in the label color (the disabled text color when
    /// disabled), as a system checkbox draws it: with a custom box image
    /// AppKit would otherwise draw the title dimmed.
    private var isColoringTitle = false

    private func applyTitleColor() {
        guard !isColoringTitle else { return }
        isColoringTitle = true
        defer { isColoringTitle = false }
        let color: NSColor = isEnabled ? .labelColor : .disabledControlTextColor
        let font = self.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: color, .font: font])
    }

    // MARK: - Hover and press

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self && area.userInfo?["apsk.checkbox"] != nil {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: ["apsk.checkbox": true]))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        applyLook(fading: false)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        applyLook(fading: true)
    }

    /// AppKit highlights the button while the mouse is down on it: the
    /// pressed look shows in the same frame.
    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        guard flag != isPressed else { return }
        isPressed = flag
        applyLook(fading: !flag)
    }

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

    // MARK: - Focus ring

    override var focusRingMaskBounds: NSRect { boxRect }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: boxRect, xRadius: Self.boxCornerRadius, yRadius: Self.boxCornerRadius).fill()
    }

    // MARK: - Look

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyLook(fading: false)
    }

    /// The box's fill, border, scale and opacity, and the mark's color, for
    /// the current value, hover, press, error and enabled state (design
    /// guide section 2.4). With `fading`, the colors move over
    /// `duration-fast` on `ease-out` (Reduce Motion: 100 ms linear); a
    /// press shows in the first frame.
    private func applyLook(fading: Bool) {
        let isChecked = state == .on
        var fill = CGColor.clear
        var border = CGColor.clear
        var mark = CGColor.white
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor
            if isChecked {
                fill = (isPressed ? accent.shadow(withLevel: 0.2) ?? accent : accent).cgColor
                border = fill
                mark = NSColor.alternateSelectedControlTextColor.cgColor
            } else {
                let base = NSColor.controlBackgroundColor
                fill = (isPressed ? base.shadow(withLevel: 0.12) ?? base : base).cgColor
                border = (isHovered || isPressed ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor).cgColor
            }
            if showsError { border = NSColor.systemRed.cgColor }
        }
        let scale = isPressed ? Self.pressedScale : 1
        let opacity: Float = isEnabled ? 1 : 0.5
        let previousFill = (boxLayer.presentation() ?? boxLayer).backgroundColor
        let previousBorder = (boxLayer.presentation() ?? boxLayer).borderColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        boxLayer.backgroundColor = fill
        boxLayer.borderColor = border
        boxLayer.transform = CATransform3DMakeScale(scale, scale, 1)
        boxLayer.opacity = opacity
        markLayer.strokeColor = mark
        CATransaction.commit()
        guard fading, window != nil else { return }
        let reduceMotion = reducesMotion()
        for (keyPath, from, to) in [("backgroundColor", previousFill, fill), ("borderColor", previousBorder, border)] {
            guard let from, from != to else { continue }
            let fade = CABasicAnimation(keyPath: keyPath)
            fade.fromValue = from
            fade.toValue = to
            fade.duration = reduceMotion ? APSKEffectEnvironment.reducedMotionCrossFadeDuration : AssetPipelineMotion.durationFast
            fade.timingFunction = reduceMotion ? CAMediaTimingFunction(name: .linear) : AssetPipelineMotion.easeOut.timingFunction
            boxLayer.add(fade, forKey: "apsk.checkbox.\(keyPath)")
        }
    }
}
#endif
