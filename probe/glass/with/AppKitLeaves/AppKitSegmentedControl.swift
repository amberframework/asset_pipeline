// AppKitSegmentedControl — `UI::SegmentedControl` drawn with layers on macOS
// (wave C6b), in two styles:
//
//   connected  (survey row 17, Material 3 connected button group): each
//              segment its own shape with a 2-point gap; the outer corners
//              round, the inner ones 8; the selected segment becomes a
//              pill of its own in the accent color; a press tightens the
//              pressed segment's inner corners to 4.
//   gliding    (survey row 55): a capsule track holds the segments, and one
//              accent pill (`APSKGlidingIndicator`) glides behind the
//              selected segment's text.
//
// The view handles its own mouse and keys (it is not a system control, so
// macOS 26's blocking tracking loop does not apply). All motion is Core
// Animation: shapes morph with `APSKShapeMorph`, colors fade with
// `APSKLayerColorFade`, and the view's frame never changes.

#if os(macOS)
import AppKit
import Foundation

/// The two looks of the segmented control (the C entry point's `style`).
enum APSKSegmentedStyle: Int32 {
    case connected = 1
    case gliding = 2
}

final class APSKAppKitSegmentedControl: NSView {
    static let connectedGap: CGFloat = 2
    static let connectedInnerRadius: CGFloat = 8
    static let connectedPressedInnerRadius: CGFloat = 4
    static let indicatorInset: CGFloat = 2

    let style: APSKSegmentedStyle
    let segmentTitles: [String]
    /// The selected segment; nil while none is.
    private(set) var selectedIndex: Int?
    /// The segment under a mouse press, from mouse-down to mouse-up.
    private(set) var pressedIndex: Int?
    /// Called once with the new index each time the person changes the
    /// selection (the C entry point fires the Crystal callback here).
    var onSelect: (Int) -> Void = { _ in }
    /// Whether Reduce Motion is on, read at each change. Tests replace it.
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn } {
        didSet { indicator?.reducesMotion = reducesMotion }
    }

    /// Each segment's frame in the view, left to right.
    let segmentFrames: [CGRect]
    /// Each segment's label.
    let textLayers: [CATextLayer]
    /// Connected: each segment's shape.
    let shapeLayers: [CAShapeLayer]
    /// Connected: the radii each shape was last given.
    private(set) var shownRadii: [APSKCornerRadii]
    /// Gliding: the track, the press tint per segment, and the pill.
    let trackLayer: CALayer?
    let pressTintLayers: [CALayer]
    let indicator: APSKGlidingIndicator?
    private var palette: APSKShapeControlPalette
    private let accessibilityElements: [APSKLayerAccessibilityElement]

    init(segments: [String], selected: Int?, style: APSKSegmentedStyle, accessibilityName: String?) {
        self.style = style
        self.segmentTitles = segments
        self.selectedIndex = selected.flatMap { segments.indices.contains($0) ? $0 : nil }
        let height = APSKShapeControlMetrics.height
        let gap = style == .connected ? Self.connectedGap : 0
        var x: CGFloat = 0
        var frames: [CGRect] = []
        for title in segments {
            let width = APSKShapeControlMetrics.textWidth(title) + 2 * APSKShapeControlMetrics.textPadding
            frames.append(CGRect(x: x, y: 0, width: width, height: height))
            x += width + gap
        }
        segmentFrames = frames
        textLayers = segments.map { APSKShapeControlLayers.textLayer($0) }
        if style == .connected {
            shapeLayers = segments.map { _ in APSKShapeControlLayers.shapeLayer() }
            trackLayer = nil
            pressTintLayers = []
            indicator = nil
        } else {
            shapeLayers = []
            let track = CALayer()
            APSKShapeControlLayers.disableActions(on: track)
            trackLayer = track
            pressTintLayers = segments.map { _ in
                let tint = CALayer()
                APSKShapeControlLayers.disableActions(on: tint)
                tint.opacity = 0
                return tint
            }
            indicator = APSKGlidingIndicator()
        }
        shownRadii = Array(repeating: .uniform(0), count: segments.count)
        palette = APSKShapeControlPalette(appearance: NSApp?.effectiveAppearance ?? NSAppearance(named: .aqua)!)
        accessibilityElements = segments.map { _ in APSKLayerAccessibilityElement() }
        super.init(frame: CGRect(origin: .zero, size: CGSize(width: max(x - gap, 0), height: height)))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        buildLayers()
        setUpAccessibility(name: accessibilityName)
        palette = APSKShapeControlPalette(appearance: effectiveAppearance)
        applyLook(spring: nil, instantColors: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { false }

    override var intrinsicContentSize: NSSize {
        let width = (segmentFrames.last?.maxX ?? 0)
        return NSSize(width: width, height: APSKShapeControlMetrics.height)
    }

    // MARK: - Layers

    private func buildLayers() {
        guard let host = layer else { return }
        let scale = contentsScale
        if let trackLayer {
            trackLayer.frame = CGRect(origin: .zero, size: intrinsicContentSize)
            trackLayer.cornerRadius = APSKShapeControlMetrics.roundRadius
            host.addSublayer(trackLayer)
        }
        for (index, shape) in shapeLayers.enumerated() {
            shape.frame = segmentFrames[index]
            host.addSublayer(shape)
        }
        for (index, tint) in pressTintLayers.enumerated() {
            let frame = indicatorFrame(for: index)
            tint.frame = frame
            tint.cornerRadius = frame.height / 2
            host.addSublayer(tint)
        }
        let lineHeight = APSKShapeControlMetrics.lineHeight
        for (index, text) in textLayers.enumerated() {
            let frame = segmentFrames[index]
            text.frame = CGRect(x: frame.minX, y: (frame.height - lineHeight) / 2, width: frame.width, height: lineHeight)
            text.contentsScale = scale
            host.addSublayer(text)
        }
        if let indicator {
            indicator.reducesMotion = reducesMotion
            indicator.install(in: host, below: pressTintLayers.first ?? textLayers.first)
            if let selectedIndex {
                let frame = indicatorFrame(for: selectedIndex)
                indicator.move(to: frame, cornerRadius: frame.height / 2, animated: false)
            }
            indicator.setVisible(selectedIndex != nil)
        }
    }

    /// The pill's frame behind a segment: the segment inset 2 points from
    /// the track, so the pill is fully round at radius 14.
    func indicatorFrame(for index: Int) -> CGRect {
        segmentFrames[index].insetBy(dx: Self.indicatorInset, dy: Self.indicatorInset)
    }

    private var contentsScale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = contentsScale
        for text in textLayers { text.contentsScale = scale }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        palette = APSKShapeControlPalette(appearance: effectiveAppearance)
        applyColors(instant: true)
    }

    // MARK: - Look

    /// The radii a connected segment takes now: round outer corners and
    /// 8-point inner ones at rest, all round when selected, inner corners
    /// at 4 while pressed.
    func targetRadii(for index: Int) -> APSKCornerRadii {
        let round = APSKShapeControlMetrics.roundRadius
        let inner: CGFloat
        if pressedIndex == index {
            inner = Self.connectedPressedInnerRadius
        } else if selectedIndex == index {
            inner = round
        } else {
            inner = Self.connectedInnerRadius
        }
        let leading = index == 0 ? round : inner
        let trailing = index == segmentTitles.count - 1 ? round : inner
        return .sides(leading: leading, trailing: trailing)
    }

    /// Brings every segment to its current look. *spring* nil sets shapes at
    /// once (mount); otherwise only the shapes whose radii changed move.
    private func applyLook(spring: APSKMotionSpring?, instantColors: Bool) {
        for (index, shape) in shapeLayers.enumerated() {
            let radii = targetRadii(for: index)
            let path = APSKShapeMorph.path(in: shape.bounds, radii: radii)
            if let spring {
                if radii != shownRadii[index] {
                    APSKShapeMorph.morph(shape, to: path, spring: spring, reducesMotion: reducesMotion())
                }
            } else {
                APSKShapeMorph.setPathWithoutAnimation(shape, to: path)
            }
            shownRadii[index] = radii
        }
        applyColors(instant: instantColors)
    }

    /// Fills and text colors. A press changes at once (on screen in the
    /// first frame); a release or a selection fades over `duration-fast`.
    private func applyColors(instant: Bool) {
        for (index, shape) in shapeLayers.enumerated() {
            let fill: CGColor
            let selected = selectedIndex == index
            if pressedIndex == index {
                fill = selected ? palette.accentPressed : palette.neutralFillPressed
            } else {
                fill = selected ? palette.accent : palette.neutralFill
            }
            if shape.fillColor != fill {
                APSKShapeControlMotion.setColor(shape, keyPath: "fillColor", to: fill, instant: instant)
            }
        }
        trackLayer?.backgroundColor = palette.track
        indicator?.setColor(palette.accent)
        for (index, tint) in pressTintLayers.enumerated() {
            tint.backgroundColor = palette.pressTint
            // The tint shows at once on a press and goes at once on the
            // release: the selection's own motion carries the release.
            tint.opacity = pressedIndex == index ? 1 : 0
        }
        for (index, text) in textLayers.enumerated() {
            let color = selectedIndex == index ? palette.onAccent : palette.label
            if text.foregroundColor != color {
                APSKShapeControlMotion.setColor(text, keyPath: "foregroundColor", to: color, instant: instant)
            }
        }
    }

    // MARK: - Input

    /// The segment under *point* (view coordinates), if any. A point in a
    /// connected control's gap belongs to neither segment.
    func segmentIndex(at point: CGPoint) -> Int? {
        segmentFrames.firstIndex { $0.contains(point) }
    }

    /// A click in a window that is not key presses the control at once, as
    /// the expressive switch and AppKit's buttons do.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        pressBegan(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        pressEnded(at: convert(event.locationInWindow, from: nil))
    }

    /// Mouse-down on a segment: the press look, in the event's own
    /// transaction (shape on `spring-interactive`, colors at once).
    func pressBegan(at point: CGPoint) {
        guard let index = segmentIndex(at: point) else { return }
        pressedIndex = index
        applyLook(spring: APSKShapeControlMotion.press, instantColors: true)
    }

    /// Mouse-up: on the pressed segment it selects it (at once, before any
    /// callback returns); anywhere else the press is let go.
    func pressEnded(at point: CGPoint) {
        guard let pressed = pressedIndex else { return }
        pressedIndex = nil
        if segmentIndex(at: point) == pressed {
            select(pressed, notifies: true)
        } else {
            applyLook(spring: APSKShapeControlMotion.release, instantColors: false)
        }
    }

    /// Selects *index* with the release motion (`spring-snappy` shapes and
    /// glide, `ease-out` colors) and calls `onSelect` once when the index
    /// changed.
    func select(_ index: Int, notifies: Bool) {
        guard segmentTitles.indices.contains(index) else { return }
        let changed = index != selectedIndex
        selectedIndex = index
        applyLook(spring: APSKShapeControlMotion.release, instantColors: false)
        if let indicator {
            let frame = indicatorFrame(for: index)
            indicator.move(to: frame, cornerRadius: frame.height / 2, animated: true)
            indicator.setVisible(true)
        }
        if changed {
            showAccessibilityValues()
            if notifies { onSelect(index) }
        }
    }

    // MARK: - Keyboard and focus

    override var acceptsFirstResponder: Bool { !segmentTitles.isEmpty }
    override var canBecomeKeyView: Bool { acceptsFirstResponder && super.canBecomeKeyView }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow?: moveSelection(by: -1)
        case .rightArrow?: moveSelection(by: 1)
        default: super.keyDown(with: event)
        }
    }

    override func moveLeft(_ sender: Any?) { moveSelection(by: -1) }
    override func moveRight(_ sender: Any?) { moveSelection(by: 1) }

    /// Moves the selection one segment left or right (it stops at the
    /// ends) and fires the callback.
    func moveSelection(by step: Int) {
        guard !segmentTitles.isEmpty else { return }
        let start = selectedIndex ?? (step > 0 ? -1 : segmentTitles.count)
        let next = min(max(start + step, 0), segmentTitles.count - 1)
        if next != selectedIndex { select(next, notifies: true) }
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        let radius = APSKShapeControlMetrics.roundRadius
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }

    // MARK: - Accessibility

    private func setUpAccessibility(name: String?) {
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        if let name, !name.isEmpty { setAccessibilityLabel(name) }
        for (index, element) in accessibilityElements.enumerated() {
            element.setAccessibilityRole(.radioButton)
            element.setAccessibilityLabel(segmentTitles[index])
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(segmentFrames[index])
            element.value = { [weak self] in NSNumber(value: self?.selectedIndex == index ? 1 : 0) }
            element.onPress = { [weak self] in
                self?.select(index, notifies: true)
                return self != nil
            }
        }
        setAccessibilityChildren(accessibilityElements)
    }

    private func showAccessibilityValues() {
        for element in accessibilityElements {
            NSAccessibility.post(element: element, notification: .valueChanged)
        }
    }

    /// The segments' accessibility elements, in order.
    var segmentAccessibilityElements: [APSKLayerAccessibilityElement] { accessibilityElements }
}

/// Builds a `UI::SegmentedControl` on macOS: the connected style (1, row 17)
/// or the gliding style (2, row 55). A change of selection fires
/// *actionToken* with the new index. Returns a +1 retained view.
@_cdecl("apsk_make_appkit_segmented_control")
public func apskMakeAppKitSegmentedControl(
    _ cSegments: UnsafePointer<UnsafePointer<CChar>?>?, _ count: Int32, _ selected: Int32,
    _ style: Int32,
    _ actionToken: UInt64,
    _ cAccessibilityLabel: UnsafePointer<CChar>?
) -> UnsafeMutableRawPointer {
    let segments = APSKCStrings.array(cSegments, count: count)
    let control = APSKAppKitSegmentedControl(
        segments: segments,
        selected: selected >= 0 ? Int(selected) : nil,
        style: APSKSegmentedStyle(rawValue: style) ?? .connected,
        accessibilityName: APSKCStrings.string(cAccessibilityLabel)
    )
    if actionToken != 0 {
        control.onSelect = { index in CallbackBridge.fire(token: actionToken, value: Double(index)) }
    }
    return Unmanaged.passRetained(control).toOpaque()
}
#endif
