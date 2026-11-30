import QuartzCore

/// Draws one icon from `APSKIcons` with one shape layer per sprite element,
/// in the sprite's paint order, so it scales to any size and each stroke can
/// draw itself in through `strokeEnd` (the same machinery as the drawn check
/// mark).
///
/// Each element is painted the way the web sprite paints its role: strokes
/// in `tintColor`, the accent in `accentColor`, and, when filled, the body
/// filled with `tintColor` and the inner details in `onFillColor`.
///
/// The layer never animates on its own: setting a property, laying out or
/// resizing changes it at once, with every implicit animation turned off.
/// Motion happens only through `setFilled(_:duration:timing:reduceMotion:)`
/// and `drawIn(duration:timing:reduceMotion:)`, which take the duration and
/// curve from the caller's motion tokens and run on the render server.
///
/// It imports only QuartzCore, so the same code builds for macOS and iOS.
/// The sprite's grid is y-down. UIKit layers are y-down already; on macOS
/// the layer flips its paths unless it sits in flipped geometry (a flipped
/// NSView), so the icon draws upright in both.
public final class APSKIconLayer: CALayer {
    /// The icon drawn.
    public var iconName: APSKIconName { didSet { rebuildElements() } }

    /// The stroke and filled-body color (the web's `currentColor`).
    public var tintColor: CGColor = CGColor(gray: 0, alpha: 1) { didSet { applyColors() } }

    /// The accent color (the web's `--ap-icon-accent`).
    public var accentColor: CGColor = CGColor(gray: 0, alpha: 1) { didSet { applyColors() } }

    /// The inner detail color on a filled body (the web's `--ap-icon-inner`).
    /// Set it to the surface the icon sits on, in each appearance, so the
    /// details read as cut-outs: the panel color in light and in dark.
    public var onFillColor: CGColor = CGColor(gray: 1, alpha: 1) { didSet { applyColors() } }

    /// The stroke width on the 24-unit grid (the web's `--ap-icon-stroke-width`).
    public var gridStrokeWidth: CGFloat = APSKIcons.strokeWidth { didSet { layoutElements() } }

    /// Whether the filled variant shows. Setting it changes the look at once;
    /// `setFilled(_:duration:timing:reduceMotion:)` moves to it.
    public var isFilled: Bool = false { didSet { applyColors() } }

    /// How much of every stroke is drawn, 0 to 1. Setting it changes the look
    /// at once; `drawIn(duration:timing:reduceMotion:)` animates it.
    public var drawProgress: CGFloat = 1 {
        didSet {
            for element in elementLayers where element.role.isStroked {
                element.layer.strokeEnd = drawProgress
            }
        }
    }

    private struct ElementLayer {
        let role: APSKIconRole
        let path: CGPath
        let layer: CAShapeLayer
    }

    private var elementLayers: [ElementLayer] = []

    public init(iconName: APSKIconName) {
        self.iconName = iconName
        super.init()
        actions = APSKIconLayer.noImplicitActions
        rebuildElements()
    }

    /// Core Animation's copy for the presentation layer. It copies the
    /// properties only; the presentation tree has its own sublayers.
    public override init(layer: Any) {
        let source = layer as? APSKIconLayer
        self.iconName = source?.iconName ?? .add
        super.init(layer: layer)
        if let source = source {
            tintColor = source.tintColor
            accentColor = source.accentColor
            onFillColor = source.onFillColor
            gridStrokeWidth = source.gridStrokeWidth
            isFilled = source.isFilled
            drawProgress = source.drawProgress
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("APSKIconLayer is created in code")
    }

    public override func layoutSublayers() {
        super.layoutSublayers()
        layoutElements()
    }

    /// Moves to the filled or outline look over *duration* seconds on
    /// *timing*. With *reduceMotion*, it is a 100 ms linear cross-fade,
    /// as the design guide's Reduce Motion rule says.
    public func setFilled(_ filled: Bool, duration: CFTimeInterval, timing: CAMediaTimingFunction,
                          reduceMotion: Bool) {
        let before = elementLayers.map { ($0.layer.fillColor, $0.layer.strokeColor) }
        isFilled = filled
        for (index, element) in elementLayers.enumerated() {
            addColorAnimation("fillColor", on: element.layer, from: before[index].0, to: element.layer.fillColor,
                              duration: reduceMotion ? 0.1 : duration,
                              timing: reduceMotion ? CAMediaTimingFunction(name: .linear) : timing)
            addColorAnimation("strokeColor", on: element.layer, from: before[index].1, to: element.layer.strokeColor,
                              duration: reduceMotion ? 0.1 : duration,
                              timing: reduceMotion ? CAMediaTimingFunction(name: .linear) : timing)
        }
    }

    /// Draws every stroke in from nothing over *duration* seconds on *timing*.
    /// With *reduceMotion*, the strokes appear whole and the icon cross-fades
    /// in over 100 ms.
    public func drawIn(duration: CFTimeInterval, timing: CAMediaTimingFunction, reduceMotion: Bool) {
        drawProgress = 1
        if reduceMotion {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.1
            fade.timingFunction = CAMediaTimingFunction(name: .linear)
            add(fade, forKey: "apsk.icon.drawIn")
            return
        }
        for element in elementLayers where element.role.isStroked {
            let draw = CABasicAnimation(keyPath: "strokeEnd")
            draw.fromValue = 0
            draw.toValue = 1
            draw.duration = duration
            draw.timingFunction = timing
            element.layer.add(draw, forKey: "apsk.icon.drawIn")
        }
    }

    /// Draws every stroke in from nothing by playing *spring* itself, as
    /// design guide section 4.3 has layers play springs: a
    /// `CASpringAnimation` with mass 1, stiffness (2π / response)² and
    /// damping 4π × damping fraction / response, running until it settles.
    /// `drawIn(spring: AssetPipelineMotion.springSmooth, reduceMotion:)`
    /// matches the web, which draws icons in over the 735 ms `spring-smooth`
    /// curve. With *reduceMotion*, the strokes appear whole and the icon
    /// cross-fades in over 100 ms.
    public func drawIn(spring: APSKMotionSpring, reduceMotion: Bool) {
        drawIn(timing: .spring(spring), reduceMotion: reduceMotion)
    }

    /// Draws every stroke in from nothing, timed by *timing* (see
    /// `APSKStrokeDrawTiming`). With *reduceMotion*, the strokes appear
    /// whole and the icon cross-fades in over 100 ms.
    public func drawIn(timing: APSKStrokeDrawTiming, reduceMotion: Bool) {
        drawProgress = 1
        if reduceMotion {
            add(Self.reducedMotionFadeIn(), forKey: "apsk.icon.drawIn")
            return
        }
        for element in elementLayers where element.role.isStroked {
            element.layer.add(APSKStrokeDraw.animation(from: 0, to: 1, timing: timing), forKey: "apsk.icon.drawIn")
        }
    }

    private static func reducedMotionFadeIn() -> CABasicAnimation {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = APSKEffectEnvironment.reducedMotionCrossFadeDuration
        fade.timingFunction = CAMediaTimingFunction(name: .linear)
        return fade
    }

    private func addColorAnimation(_ keyPath: String, on layer: CAShapeLayer, from: CGColor?, to: CGColor?,
                                   duration: CFTimeInterval, timing: CAMediaTimingFunction) {
        guard from != to else { return }
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from ?? CGColor(gray: 0, alpha: 0)
        animation.toValue = to ?? CGColor(gray: 0, alpha: 0)
        animation.duration = duration
        animation.timingFunction = timing
        layer.add(animation, forKey: "apsk.icon.\(keyPath)")
    }

    /// Every property a shape layer would otherwise animate implicitly.
    private static var noImplicitActions: [String: CAAction] {
        let none = NSNull()
        let keys = ["bounds", "position", "frame", "path", "lineWidth", "strokeEnd", "strokeStart",
                    "strokeColor", "fillColor", "opacity", "hidden", "transform", "sublayers",
                    "contents", "onOrderIn", "onOrderOut"]
        return Dictionary(uniqueKeysWithValues: keys.map { ($0, none as CAAction) })
    }

    private func rebuildElements() {
        elementLayers.forEach { $0.layer.removeFromSuperlayer() }
        elementLayers = APSKIcons.glyph(iconName).elements.map { element in
            let layer = CAShapeLayer()
            layer.actions = APSKIconLayer.noImplicitActions
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.strokeEnd = drawProgress
            addSublayer(layer)
            return ElementLayer(role: element.role, path: element.path, layer: layer)
        }
        layoutElements()
        applyColors()
    }

    /// Whether the paths must be flipped to draw upright: on macOS, unless an
    /// ancestor flips the geometry; never on iOS, where layers are y-down.
    private var needsFlippedPaths: Bool {
        #if os(macOS)
        return !contentsAreFlipped()
        #else
        return false
        #endif
    }

    private func layoutElements() {
        let side = min(bounds.width, bounds.height)
        guard side > 0 else { return }
        let scale = side / APSKIcons.gridSize
        var transform = CGAffineTransform(translationX: bounds.midX - side / 2, y: bounds.midY - side / 2)
        if needsFlippedPaths {
            transform = CGAffineTransform(translationX: bounds.midX - side / 2, y: bounds.midY + side / 2)
                .scaledBy(x: 1, y: -1)
        }
        transform = transform.scaledBy(x: scale, y: scale)
        for element in elementLayers {
            element.layer.frame = bounds
            element.layer.lineWidth = element.role.isStroked ? gridStrokeWidth * scale : 0
            element.layer.path = element.path.copy(using: &transform)
        }
    }

    private func applyColors() {
        for element in elementLayers {
            let layer = element.layer
            switch element.role {
            case .line:
                layer.strokeColor = tintColor
                layer.fillColor = nil
            case .body:
                layer.strokeColor = tintColor
                layer.fillColor = isFilled ? tintColor : tintColor.copy(alpha: 0)
            case .inner:
                layer.strokeColor = isFilled ? onFillColor : tintColor
                layer.fillColor = nil
            case .ring:
                layer.strokeColor = tintColor
                layer.fillColor = accentColor
            case .dot:
                layer.strokeColor = nil
                layer.fillColor = accentColor
            case .innerDot:
                layer.strokeColor = nil
                layer.fillColor = isFilled ? onFillColor : tintColor
            case .solid:
                layer.strokeColor = tintColor
                layer.fillColor = tintColor
            }
        }
    }
}
