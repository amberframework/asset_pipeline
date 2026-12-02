// AppKitSplitButton — the split button (survey row 16, Material 3 split
// button) drawn with layers on macOS (wave C6b): two halves of one accent
// pill with a 2-point gap. The primary half runs the main action; the menu
// half opens a menu of more actions, and while it is open it becomes a
// circle and its chevron turns over.
//
// The view handles its own mouse and keys. The halves' corners morph with
// `APSKShapeMorph`, the chevron turns with a spring on its transform, and
// the view's frame never changes.

#if os(macOS)
import AppKit
import Foundation

final class APSKAppKitSplitButton: NSView, NSMenuDelegate {
    enum Half: Equatable {
        case primary
        case menu
    }

    static let gap: CGFloat = 2
    static let menuWidth: CGFloat = 32
    static let innerRadius: CGFloat = 4
    static let pressedInnerRadius: CGFloat = 8
    static let menuOffset: CGFloat = 4
    static let chevronKey = "apsk.split.chevron"

    let title: String
    let itemTitles: [String]
    /// Each item's SF Symbol name, nil for none (parallel to `itemTitles`).
    let itemSymbols: [String?]
    /// Whether each item is destructive (parallel to `itemTitles`).
    let itemIsDestructive: [Bool]
    let primaryFrame: CGRect
    let menuFrame: CGRect
    let primaryShape = APSKShapeControlLayers.shapeLayer()
    let menuShape = APSKShapeControlLayers.shapeLayer()
    let titleLayer: CATextLayer
    /// The chevron: a white layer masked by the `chevron.down` symbol, so
    /// it turns as one layer.
    let chevronLayer = CALayer()
    private let chevronMask = CALayer()
    let itemMenu: NSMenu

    /// The half under a mouse press, from mouse-down to mouse-up.
    private(set) var pressedHalf: Half?
    /// Whether the menu is showing.
    private(set) var isMenuOpen = false
    /// The radii each half was last given.
    private(set) var shownPrimaryRadii = APSKCornerRadii.uniform(0)
    private(set) var shownMenuRadii = APSKCornerRadii.uniform(0)

    /// Called when the primary half is clicked or space or return is
    /// pressed (the C entry point fires the primary token).
    var onPrimary: () -> Void = {}
    /// Called with an item's index when it is chosen from the menu.
    var onItem: (Int) -> Void = { _ in }
    /// Whether Reduce Motion is on, read at each change. Tests replace it.
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }
    /// Runs the menu's tracking loop. It is called on the run-loop turn
    /// after the open motion was committed; tests replace it.
    var presentMenu: (NSMenu, NSPoint, NSView) -> Void = { menu, location, view in
        menu.popUp(positioning: nil, at: location, in: view)
    }
    /// Defers the menu to the next run-loop turn, so the open motion's
    /// transaction commits (and the render server starts it) before the
    /// menu's tracking loop holds the main thread.
    var nextTurn: (@escaping () -> Void) -> Void = { work in DispatchQueue.main.async(execute: work) }

    private var palette: APSKShapeControlPalette
    let primaryElement = APSKLayerAccessibilityElement()
    let menuElement = APSKLayerAccessibilityElement()

    init(title: String, items: [String], symbols: [String?] = [], destructive: [Bool] = [],
         accessibilityName: String?) {
        self.title = title
        self.itemTitles = items
        self.itemSymbols = items.indices.map { symbols.indices.contains($0) ? symbols[$0] : nil }
        self.itemIsDestructive = items.indices.map { destructive.indices.contains($0) && destructive[$0] }
        let height = APSKShapeControlMetrics.height
        let primaryWidth = APSKShapeControlMetrics.textWidth(title) + 2 * APSKShapeControlMetrics.textPadding
        primaryFrame = CGRect(x: 0, y: 0, width: primaryWidth, height: height)
        menuFrame = CGRect(x: primaryWidth + Self.gap, y: 0, width: Self.menuWidth, height: height)
        titleLayer = APSKShapeControlLayers.textLayer(title)
        itemMenu = NSMenu()
        palette = APSKShapeControlPalette(appearance: NSApp?.effectiveAppearance ?? NSAppearance(named: .aqua)!)
        super.init(frame: CGRect(x: 0, y: 0, width: menuFrame.maxX, height: height))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        buildMenu()
        buildLayers()
        setUpAccessibility(name: accessibilityName)
        palette = APSKShapeControlPalette(appearance: effectiveAppearance)
        applyLook(spring: nil, instantColors: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { false }

    override var intrinsicContentSize: NSSize {
        NSSize(width: menuFrame.maxX, height: APSKShapeControlMetrics.height)
    }

    // MARK: - Layers and menu

    private func buildMenu() {
        itemMenu.autoenablesItems = false
        itemMenu.delegate = self
        for (index, itemTitle) in itemTitles.enumerated() {
            let item = NSMenuItem(title: itemTitle, action: #selector(itemChosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            let destructive = itemIsDestructive[index]
            if let symbolName = itemSymbols[index],
               let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
                item.image = destructive
                    ? symbol.withSymbolConfiguration(NSImage.SymbolConfiguration(hierarchicalColor: .systemRed)) ?? symbol
                    : symbol
            }
            // A destructive item reads in the system red, as SwiftUI draws a
            // destructive menu item (MenuButton).
            if destructive {
                item.attributedTitle = NSAttributedString(
                    string: itemTitle,
                    attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.menuFont(ofSize: 0)])
            }
            itemMenu.addItem(item)
        }
    }

    private func buildLayers() {
        guard let host = layer else { return }
        let scale = contentsScale
        primaryShape.frame = primaryFrame
        menuShape.frame = menuFrame
        host.addSublayer(primaryShape)
        host.addSublayer(menuShape)
        let lineHeight = APSKShapeControlMetrics.lineHeight
        titleLayer.frame = CGRect(x: primaryFrame.minX, y: (primaryFrame.height - lineHeight) / 2,
                                  width: primaryFrame.width, height: lineHeight)
        titleLayer.contentsScale = scale
        host.addSublayer(titleLayer)

        let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        let symbol = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        let size = symbol?.size ?? CGSize(width: 10, height: 6)
        APSKShapeControlLayers.disableActions(on: chevronLayer)
        APSKShapeControlLayers.disableActions(on: chevronMask)
        // The chevron turns about its center, so its frame is centered on
        // the menu half and stays put; only its transform moves.
        chevronLayer.bounds = CGRect(origin: .zero, size: size)
        chevronLayer.position = CGPoint(x: menuFrame.midX, y: menuFrame.midY)
        chevronMask.frame = chevronLayer.bounds
        chevronMask.contentsGravity = .resizeAspect
        chevronMask.contents = symbol?.layerContents(forContentsScale: scale)
        chevronMask.contentsScale = scale
        chevronLayer.mask = chevronMask
        host.addSublayer(chevronLayer)
    }

    private var contentsScale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = contentsScale
        titleLayer.contentsScale = scale
        chevronMask.contentsScale = scale
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        palette = APSKShapeControlPalette(appearance: effectiveAppearance)
        applyColors(instant: true)
    }

    // MARK: - Look

    /// The primary half: round leading corners, inner (trailing) corners 4
    /// at rest and 8 while pressed.
    var targetPrimaryRadii: APSKCornerRadii {
        .sides(leading: APSKShapeControlMetrics.roundRadius,
               trailing: pressedHalf == .primary ? Self.pressedInnerRadius : Self.innerRadius)
    }

    /// The menu half: round trailing corners, inner (leading) corners 4 at
    /// rest and 8 while pressed; a full circle while the menu is open.
    var targetMenuRadii: APSKCornerRadii {
        let round = APSKShapeControlMetrics.roundRadius
        if isMenuOpen { return .uniform(round) }
        return .sides(leading: pressedHalf == .menu ? Self.pressedInnerRadius : Self.innerRadius, trailing: round)
    }

    /// The chevron's turn: pi while the menu is open (pointing up), else 0.
    var targetChevronAngle: CGFloat { isMenuOpen ? .pi : 0 }

    private func applyLook(spring: APSKMotionSpring?, instantColors: Bool) {
        let reduced = reducesMotion()
        shownPrimaryRadii = shape(primaryShape, to: targetPrimaryRadii, from: shownPrimaryRadii, spring: spring, reduced: reduced)
        shownMenuRadii = shape(menuShape, to: targetMenuRadii, from: shownMenuRadii, spring: spring, reduced: reduced)
        turnChevron(animatedWith: spring, reduced: reduced)
        applyColors(instant: instantColors)
    }
    
    /// Gives *layer* the shape of *radii*: at once with no *spring* (mount),
    /// else a morph when the radii changed. Returns the radii now shown.
    private func shape(_ layer: CAShapeLayer, to radii: APSKCornerRadii, from shown: APSKCornerRadii,
                       spring: APSKMotionSpring?, reduced: Bool) -> APSKCornerRadii {
        let path = APSKShapeMorph.path(in: layer.bounds, radii: radii)
        if let spring {
            if radii != shown { APSKShapeMorph.morph(layer, to: path, spring: spring, reducesMotion: reduced) }
        } else {
            APSKShapeMorph.setPathWithoutAnimation(layer, to: path)
        }
        return radii
    }
    
    /// Turns the chevron to `targetChevronAngle`: a spring from the angle
    /// it shows now, or at once (mount), or at once under the 100 ms
    /// cross-fade with Reduce Motion on.
    private func turnChevron(animatedWith spring: APSKMotionSpring?, reduced: Bool) {
        let target = targetChevronAngle
        let current = (chevronLayer.value(forKeyPath: "transform.rotation.z") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
        guard abs(current - target) > 0.0001 else { return }
        let shown = (chevronLayer.presentation()?.value(forKeyPath: "transform.rotation.z") as? NSNumber)
            .map { CGFloat($0.doubleValue) } ?? current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        chevronLayer.transform = CATransform3DMakeRotation(target, 0, 0, 1)
        CATransaction.commit()
        guard let spring else {
            chevronLayer.removeAnimation(forKey: Self.chevronKey)
            return
        }
        guard !reduced else {
            APSKShapeMorph.crossFade(chevronLayer, key: Self.chevronKey)
            return
        }
        let turn = APSKEffectSpring.animation(keyPath: "transform.rotation.z", response: spring.response,
                                              dampingFraction: spring.dampingFraction)
        turn.fromValue = shown
        turn.toValue = target
        chevronLayer.add(turn, forKey: Self.chevronKey)
    }

    /// Fills and glyph colors. A press darkens its half at once (on screen
    /// in the first frame); a release fades back over `duration-fast`.
    private func applyColors(instant: Bool) {
        let primaryFill = pressedHalf == .primary ? palette.accentPressed : palette.accent
        let menuFill = pressedHalf == .menu ? palette.accentPressed : palette.accent
        if primaryShape.fillColor != primaryFill {
            APSKShapeControlMotion.setColor(primaryShape, keyPath: "fillColor", to: primaryFill, instant: instant)
        }
        if menuShape.fillColor != menuFill {
            APSKShapeControlMotion.setColor(menuShape, keyPath: "fillColor", to: menuFill, instant: instant)
        }
        titleLayer.foregroundColor = palette.onAccent
        chevronLayer.backgroundColor = palette.onAccent
    }

    // MARK: - Input

    func half(at point: CGPoint) -> Half? {
        if primaryFrame.contains(point) { return .primary }
        if menuFrame.contains(point) { return .menu }
        return nil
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

    /// Mouse-down on a half: it darkens at once and its inner corners grow
    /// to 8 on `spring-interactive`, in the event's own transaction.
    func pressBegan(at point: CGPoint) {
        guard let half = half(at: point) else { return }
        pressedHalf = half
        applyLook(spring: APSKShapeControlMotion.press, instantColors: true)
    }

    /// Mouse-up: the release motion, then the half's action when the mouse
    /// is still on it.
    func pressEnded(at point: CGPoint) {
        guard let pressed = pressedHalf else { return }
        pressedHalf = nil
        let inside = half(at: point) == pressed
        if inside && pressed == .menu {
            openMenu()
            return
        }
        applyLook(spring: APSKShapeControlMotion.release, instantColors: false)
        if inside { onPrimary() }
    }

    /// Opens the menu: the menu half becomes a circle and the chevron turns
    /// over (`spring-snappy`, committed in this turn), then the menu shows
    /// under the menu half, leading edges aligned, 4 points below.
    func openMenu() {
        guard !isMenuOpen else { return }
        isMenuOpen = true
        applyLook(spring: APSKShapeControlMotion.release, instantColors: false)
        let location = NSPoint(x: menuFrame.minX, y: menuFrame.minY - Self.menuOffset)
        nextTurn { [weak self] in
            guard let self, self.isMenuOpen else { return }
            self.presentMenu(self.itemMenu, location, self)
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard isMenuOpen else { return }
        isMenuOpen = false
        applyLook(spring: APSKShapeControlMotion.release, instantColors: false)
    }

    @objc func itemChosen(_ sender: NSMenuItem) {
        onItem(sender.tag)
    }

    // MARK: - Keyboard and focus

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { super.canBecomeKeyView }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .downArrow?:
            openMenu()
        case .carriageReturn?, .enter?:
            onPrimary()
        default:
            if event.charactersIgnoringModifiers == " " {
                onPrimary()
            } else {
                super.keyDown(with: event)
            }
        }
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        let radius = APSKShapeControlMetrics.roundRadius
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }

    // MARK: - Accessibility

    private func setUpAccessibility(name: String?) {
        let label = (name?.isEmpty == false ? name : nil) ?? title
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(label)
        primaryElement.setAccessibilityRole(.button)
        primaryElement.setAccessibilityLabel(label)
        primaryElement.setAccessibilityParent(self)
        primaryElement.setAccessibilityFrameInParentSpace(primaryFrame)
        primaryElement.onPress = { [weak self] in
            self?.onPrimary()
            return self != nil
        }
        menuElement.setAccessibilityRole(.menuButton)
        menuElement.setAccessibilityLabel("More options for \(label)")
        menuElement.setAccessibilityParent(self)
        menuElement.setAccessibilityFrameInParentSpace(menuFrame)
        menuElement.onPress = { [weak self] in
            self?.openMenu()
            return self != nil
        }
        setAccessibilityChildren([primaryElement, menuElement])
    }
}

/// Builds a split button on macOS: the primary half fires *primaryToken*,
/// and each menu item fires its own token (value 0; a token of 0 fires
/// nothing). Returns a +1 retained view.
@_cdecl("apsk_make_appkit_split_button")
public func apskMakeAppKitSplitButton(
    _ cLabel: UnsafePointer<CChar>?,
    _ cItemLabels: UnsafePointer<UnsafePointer<CChar>?>?, _ itemCount: Int32,
    _ itemTokens: UnsafePointer<UInt64>?,
    _ cItemSymbols: UnsafePointer<UnsafePointer<CChar>?>?,
    _ itemDestructive: UnsafePointer<Int32>?,
    _ primaryToken: UInt64,
    _ cAccessibilityLabel: UnsafePointer<CChar>?
) -> UnsafeMutableRawPointer {
    let items = APSKCStrings.array(cItemLabels, count: itemCount)
    let tokens: [UInt64] = itemTokens.map { pointer in (0..<items.count).map { pointer[$0] } }
        ?? Array(repeating: 0, count: items.count)
    // A NULL or empty symbol name is no symbol.
    let symbols: [String?] = (0..<items.count).map { index in
        guard let name = cItemSymbols?[index] else { return nil }
        let symbolName = String(cString: name)
        return symbolName.isEmpty ? nil : symbolName
    }
    let destructive: [Bool] = (0..<items.count).map { index in (itemDestructive?[index] ?? 0) != 0 }
    let button = APSKAppKitSplitButton(title: APSKCStrings.string(cLabel) ?? "", items: items,
                                       symbols: symbols, destructive: destructive,
                                       accessibilityName: APSKCStrings.string(cAccessibilityLabel))
    button.onPrimary = { CallbackBridge.fire(token: primaryToken, value: 0) }
    button.onItem = { index in
        guard tokens.indices.contains(index) else { return }
        CallbackBridge.fire(token: tokens[index], value: 0)
    }
    return Unmanaged.passRetained(button).toOpaque()
}
#endif
