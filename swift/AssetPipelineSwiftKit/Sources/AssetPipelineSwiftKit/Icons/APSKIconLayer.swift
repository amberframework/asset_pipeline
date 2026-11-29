import QuartzCore

/// Draws one icon from `APSKIcons` with shape layers, so it scales to any
/// size and its strokes can draw themselves in through `strokeEnd` (the
/// same machinery as the drawn check mark).
///
/// The layer paints each drawing role the way the web sprite does:
/// strokes in `tintColor`, the accent dot in `accentColor`, and, when
/// `isFilled` is true, the body filled with `tintColor` and the inner
/// details stroked in `onFillColor`. The layer itself never animates: an
/// effect sets `isFilled` or `drawProgress` inside its own
/// `CATransaction`, with the duration and curve from the motion tokens.
///
/// It imports only QuartzCore, so the same code builds for macOS and iOS.
/// The layer flips its geometry, so the sprite's y-down grid draws upright
/// in an AppKit layer tree as well as a UIKit one.
public final class APSKIconLayer: CALayer {
    /// The icon drawn.
    public var iconName: APSKIconName { didSet { rebuildPaths() } }

    /// The stroke and filled-body color (the web's `currentColor`).
    public var tintColor: CGColor = CGColor(gray: 0, alpha: 1) { didSet { applyColors() } }

    /// The accent dot's color (the web's `--ap-icon-accent`).
    public var accentColor: CGColor = CGColor(gray: 0, alpha: 1) { didSet { applyColors() } }

    /// The inner detail color on a filled body (the web's `--ap-icon-inner`).
    public var onFillColor: CGColor = CGColor(gray: 1, alpha: 1) { didSet { applyColors() } }

    /// The stroke width on the 24-unit grid (the web's `--ap-icon-stroke-width`).
    public var gridStrokeWidth: CGFloat = APSKIcons.strokeWidth { didSet { rebuildPaths() } }

    /// Whether the filled variant shows. Changing it inside an animated
    /// `CATransaction` cross-fades the fill on the render server.
    public var isFilled: Bool = false { didSet { applyColors() } }

    /// How much of every stroke is drawn, 0 to 1 (draw-in).
    public var drawProgress: CGFloat = 1 {
        didSet { strokeLayers.forEach { $0.strokeEnd = drawProgress } }
    }

    private let bodyFillLayer = CAShapeLayer()
    private let solidFillLayer = CAShapeLayer()
    private let lineLayer = CAShapeLayer()
    private let innerLayer = CAShapeLayer()
    private let accentFillLayer = CAShapeLayer()
    private let ringLayer = CAShapeLayer()
    private let innerDotLayer = CAShapeLayer()

    private var strokeLayers: [CAShapeLayer] { [lineLayer, innerLayer, ringLayer] }

    private var allLayers: [CAShapeLayer] {
        [bodyFillLayer, solidFillLayer, lineLayer, innerLayer, innerDotLayer, accentFillLayer, ringLayer]
    }

    public init(iconName: APSKIconName) {
        self.iconName = iconName
        super.init()
        isGeometryFlipped = true
        // Paint order matches the sprite: fills under strokes, the accent
        // dot over the line it sits on.
        for layer in allLayers {
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.fillColor = nil
            layer.strokeColor = nil
            addSublayer(layer)
        }
        rebuildPaths()
        applyColors()
    }

    public override init(layer: Any) {
        let source = layer as? APSKIconLayer
        self.iconName = source?.iconName ?? .add
        super.init(layer: layer)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("APSKIconLayer is created in code")
    }

    public override func layoutSublayers() {
        super.layoutSublayers()
        rebuildPaths()
    }

    private func rebuildPaths() {
        let side = min(bounds.width, bounds.height)
        guard side > 0 else { return }
        let scale = side / APSKIcons.gridSize
        var transform = CGAffineTransform(
            translationX: bounds.midX - side / 2,
            y: bounds.midY - side / 2
        ).scaledBy(x: scale, y: scale)
        let glyph = APSKIcons.glyph(iconName)

        func scaled(_ path: CGPath) -> CGPath {
            path.copy(using: &transform) ?? path
        }

        let lines = CGMutablePath()
        lines.addPath(scaled(glyph.line))
        lines.addPath(scaled(glyph.body))
        lines.addPath(scaled(glyph.solid))
        let accentFills = CGMutablePath()
        accentFills.addPath(scaled(glyph.dot))
        accentFills.addPath(scaled(glyph.ring))

        for layer in allLayers {
            layer.frame = bounds
            layer.lineWidth = gridStrokeWidth * scale
        }
        bodyFillLayer.path = scaled(glyph.body)
        solidFillLayer.path = scaled(glyph.solid)
        lineLayer.path = lines
        innerLayer.path = scaled(glyph.inner)
        innerDotLayer.path = scaled(glyph.innerDot)
        accentFillLayer.path = accentFills
        ringLayer.path = scaled(glyph.ring)
        applyColors()
    }

    private func applyColors() {
        bodyFillLayer.fillColor = tintColor
        bodyFillLayer.opacity = isFilled ? 1 : 0
        solidFillLayer.fillColor = tintColor
        lineLayer.strokeColor = tintColor
        innerLayer.strokeColor = isFilled ? onFillColor : tintColor
        innerDotLayer.fillColor = isFilled ? onFillColor : tintColor
        accentFillLayer.fillColor = accentColor
        ringLayer.strokeColor = tintColor
    }
}
