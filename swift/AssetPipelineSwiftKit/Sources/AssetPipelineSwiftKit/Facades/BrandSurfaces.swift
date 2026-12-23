#if os(macOS)
    import AppKit

    // Use the entire field as the alignment rectangle. AppKit otherwise
    // positions the two side bearings of a label outside its container.
    class ComponentLabel: NSTextField {
        override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    }
    // AppKit shares its field editor across controls. Reapply the cell's
    // variable font and metrics every time the editor changes owner.
    extension NSTextField {
        func alignEditor() {
            guard let text = currentEditor() as? NSTextView, let font else { return }
            text.font = font
            text.typingAttributes[.font] = font
            text.textContainerInset = .zero
            text.layoutManager?.usesFontLeading = true
        }
    }
    // Use the same TextKit line fragment as the shared field editor. The
    // default cell draws a separate Core Text line with different leading.
    final class ComponentInputCell: NSTextFieldCell {
        override func drawInterior(withFrame frame: NSRect, in view: NSView) {
            guard !stringValue.isEmpty, let font, let textColor, (view as? NSTextField)?.currentEditor() == nil else {
                super.drawInterior(withFrame: frame, in: view)
                return
            }
            let storage = NSTextStorage(string: stringValue, attributes: [
                .font: font, .foregroundColor: textColor,
            ])
            let manager = NSLayoutManager()
            manager.usesFontLeading = true
            let container = NSTextContainer(containerSize: frame.size)
            container.lineFragmentPadding = 2
            container.maximumNumberOfLines = 1
            container.lineBreakMode = .byClipping
            manager.addTextContainer(container)
            storage.addLayoutManager(manager)
            let range = manager.glyphRange(for: container)
            // The borderless single-line cell positions the field editor's
            // baseline two points above a standalone TextKit line.
            let origin = NSPoint(x: frame.minX, y: frame.minY - 2)
            manager.drawGlyphs(forGlyphRange: range, at: origin)
        }
    }
    final class ComponentInput: ComponentLabel {
        override class var cellClass: AnyClass? {
            get { ComponentInputCell.self }
            set { super.cellClass = newValue }
        }
        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted { alignEditor() }
            return accepted
        }
    }
    class ComponentSecret: NSSecureTextField {
        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted { alignEditor() }
            return accepted
        }
        override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
    }

#else
    import UIKit
#endif

// Surface decoration is independent of the contained native layout.
final class BrandSurface: APSKPlatformView {
    typealias S = ComponentStyle
    var fill = "", line = "", folded = false, dashed = false, focusActive = false
    var radius: CGFloat = 0
    var applyOptions: ((ComponentOptions, Bool) -> Bool)?
    var onPress: (() -> Void)?
    var elevation: CGFloat = 0
    var natural = CGSize(width: -1, height: -1)
    override var intrinsicContentSize: CGSize { natural }
    #if os(macOS)
        override var isFlipped: Bool { true }
        // A flat surface uses layer properties. Repainting the entire
        // sidebar or sheet also repaints all of its descendants on AppKit.
        override var wantsUpdateLayer: Bool {
            !dashed && S.color(fill + "End").cgColor.alpha == 0
        }
        private var cornerFold: CAShapeLayer?
        private func layoutFold() {
            guard folded else {
                cornerFold?.removeFromSuperlayer()
                cornerFold = nil
                return
            }
            let shape = cornerFold ?? CAShapeLayer()
            if cornerFold == nil {
                layer?.addSublayer(shape)
                cornerFold = shape
            }
            shape.frame = bounds
            shape.path = foldPath()
            shape.fillColor = S.color("flap").cgColor
            shape.strokeColor = S.color("crease").cgColor
            shape.lineWidth = 0.8
        }
        override func updateLayer() {
            guard let layer else { return }
            layer.backgroundColor = S.color(fill).cgColor
            layoutFold()
            layer.cornerRadius = radius
            let focused = focusActive && line != "error"
            layer.borderColor = S.color(focused ? "accent" : line).cgColor
            layer.borderWidth = focused ? 1.5 : line.isEmpty ? 0 : 1
            effects()
        }
        override var acceptsFirstResponder: Bool { onPress != nil }
        override func mouseUp(with event: NSEvent) {
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            if let onPress { onPress() } else { super.mouseUp(with: event) }
        }
        override func keyDown(with event: NSEvent) {
            if let onPress, [36, 49].contains(event.keyCode) {
                onPress()
            } else {
                super.keyDown(with: event)
            }
        }
        override func accessibilityPerformPress() -> Bool {
            onPress?()
            return onPress != nil
        }
        override func layout() {
            super.layout()
            if folded { layoutFold() }
            effects()
        }
    #else
        override func layoutSubviews() {
            super.layoutSubviews()
            effects()
        }
        override func accessibilityActivate() -> Bool {
            onPress?()
            return onPress != nil
        }
        @objc func tap() { onPress?() }
    #endif
    init(_ fill: String = "", radius: CGFloat = 0, line: String = "") {
        super.init(frame: .zero)
        self.fill = fill
        self.radius = radius
        self.line = line
        #if os(macOS)
            wantsLayer = true
        #else
            isOpaque = false
            backgroundColor = .clear
        #endif
    }
    required init?(coder: NSCoder) { nil }
    func primaryAction(_ action: @escaping () -> Void) {
        onPress = action
        #if os(macOS)
            setAccessibilityRole(.group)
        #else
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(tap))
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        #endif
    }
    private var band: CAGradientLayer?
    func shimmer() {
        let stripe = CAGradientLayer()
        stripe.colors = [S.color("skeleton").cgColor, S.color("shine").cgColor, S.color("skeleton").cgColor]
        stripe.startPoint = CGPoint(x: 0, y: 0.5)
        stripe.endPoint = CGPoint(x: 1, y: 0.5)
        // The model layer also supplies the still, reduced-motion appearance.
        stripe.locations = [0, 0.25, 0.75]
        componentLayer.addSublayer(stripe)
        band = stripe
        guard !S.reduced else { return }
        let animation = CABasicAnimation(keyPath: "locations")
        animation.fromValue = [-1, -0.5, 0]
        animation.toValue = [1, 1.5, 2]
        animation.duration = S.time("shimmer")
        animation.repeatCount = .infinity
        stripe.add(animation, forKey: "shimmer")
    }
    func effects() {
        band?.frame = bounds
        band?.cornerRadius = radius
        let l = componentLayer
        guard focusActive || elevation > 0 else {
            l.shadowOpacity = 0
            return
        }
        let tint = focusActive ? (line == "error" ? "error" : "accent") : "shadow"
        l.shadowColor = S.color(tint).cgColor
        l.shadowOffset = CGSize(width: 0, height: focusActive ? 0 : 5)
        l.shadowRadius = focusActive ? (S.dark ? 6 : 0.3) : elevation
        l.shadowOpacity = focusActive ? 0.3 : S.dark ? 0.4 : 0.09
        l.shadowPath = CGPath(
            roundedRect: bounds.insetBy(dx: focusActive ? -3 : 0, dy: focusActive ? -3 : 0),
            cornerWidth: radius + 2, cornerHeight: radius + 2, transform: nil)
    }
    private func foldPath() -> CGPath {
        let size: CGFloat = fill == "sheet" ? S.section + 2 : S.space(5) - 2
        let right = bounds.maxX
        let path = CGMutablePath()
        path.move(to: CGPoint(x: right - size, y: 0))
        path.addLine(to: CGPoint(x: right - size, y: size - 5))
        path.addQuadCurve(to: CGPoint(x: right - size + 5, y: size), control: CGPoint(x: right - size, y: size))
        path.addLine(to: CGPoint(x: right, y: size))
        path.closeSubpath()
        return path
    }

    override func draw(_ rect: CGRect) {
        S.shape(
            bounds, fill: fill, radius: radius, line: line, focused: focusActive && line != "error",
            dashed: dashed)
        guard folded, let ctx = S.context else { return }
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.addPath(foldPath())
        ctx.setFillColor(S.color("flap").cgColor)
        ctx.setStrokeColor(S.color("crease").cgColor)
        ctx.setLineWidth(0.8)
        ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
    }
}
#if os(iOS)
    extension BrandSurface: UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool
        {
            var ancestor = touch.view
            while let v = ancestor, v !== self {
                if v is UIControl || v is UITextView || (v as? BrandSurface)?.onPress != nil { return false }
                ancestor = v.superview
            }
            return true
        }
    }
#endif

final class BrandImage: APSKPlatformView {
    var resource: String
    let glyph: Bool
    let natural: CGSize
    var round: Bool
    var tone: String
    init(_ resource: String, _ size: CGSize, glyph: Bool = false, round: Bool = false, tone: String = "link")
    {
        self.resource = resource
        self.natural = size
        self.glyph = glyph
        self.round = round
        self.tone = tone
        super.init(frame: .zero)
        #if os(iOS)
            isOpaque = false
            isUserInteractionEnabled = false
        #endif
        #if os(macOS)
            if !glyph { wantsLayer = true }
        #endif
        sizeToContent()
        sizeToContent(false)
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: CGSize { natural }
    #if os(macOS)
        override var isFlipped: Bool { true }
        override var wantsUpdateLayer: Bool { !glyph }
        override func updateLayer() {
            guard let layer, let image = ComponentStyle.resource(resource) else { return }
            let art = natural.width == -1 || round
            layer.contents = (image.representations.first as? NSBitmapImageRep)?.cgImage
                ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            layer.contentsGravity = art ? .resizeAspectFill : .resize
            layer.masksToBounds = true
            layer.cornerRadius = round ? bounds.height / 2 : art ? ComponentStyle.radius : 0
            layer.borderWidth = art ? 1 : 0
            layer.borderColor = ComponentStyle.color(round ? "strong" : "line").cgColor
        }
    #endif
    override func draw(_ rect: CGRect) {
        guard let ctx = ComponentStyle.context else { return }
        if glyph {
            ComponentStyle.drawGlyph(resource, in: bounds, tint: ComponentStyle.color(tone), context: ctx)
            return
        }
        guard let image = ComponentStyle.resource(resource) else { return }
        let art = natural.width == -1 || round
        let r = round ? bounds.height / 2 : art ? ComponentStyle.radius : 0
        let path = CGPath(roundedRect: bounds, cornerWidth: r, cornerHeight: r, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        func paint(_ area: CGRect) {
            #if os(macOS)
                image.draw(
                    in: area, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                    hints: nil)
            #else
                image.draw(in: area)
            #endif
        }
        if art {
            let ratio = image.size.width / max(1, image.size.height)
            let h = bounds.height * (round ? 1.055 : 1)
            let w = h * ratio
            if w < bounds.width { paint(bounds) }
            paint(CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h))
            ctx.addPath(path)
            ctx.setStrokeColor(ComponentStyle.color(round ? "strong" : "line").cgColor)
            ctx.setLineWidth(2)
            ctx.strokePath()
        } else {
            paint(bounds)
        }
        ctx.restoreGState()
    }
}

@MainActor enum BrandTypography {
    typealias S = ComponentStyle
    static func label(
        _ text: String, role: String = "", emphasis: String? = nil, icon: String? = nil, center: Bool = false
    ) -> APSKPlatformView {
        var size: CGFloat = 14
        var face = "body"
        var ink = "ink"
        var weight: UInt16 = 600
        switch role {
        case "Display":
            size = S.compact ? 30 : 36
            face = "display"
            weight = 700
        case "Heading":
            size = S.compact ? 21 : 26
            face = "display"
            weight = 720
        case "Title":
            size = S.compact ? 17 : 22
            face = "display"
        case "Status", "PositiveStatus":
            size = 22
            face = "display"
            ink = role == "Status" ? "link" : "positiveInk"
        case "Brand":
            size = 24
            face = "display"
        case "Subtitle":
            size = 13.5
            ink = "muted"
            weight = 400
        case "Footnote":
            size = 10.5
            ink = "muted"
            weight = 600
        case "Caption":
            size = 13
            ink = "soft"
        case "Accent":
            size = 12
            ink = "link"
        case "Emblem": ink = "link"
        case "Identifier":
            size = 11
            ink = "muted"
            face = "mono"
        case "Eyebrow":
            size = 11
            ink = "link"
            weight = 760
        case "Success":
            size = 13
            ink = "positiveInk"
        case "Warning", "Destructive":
            size = 13
            ink = "error"
        default: break
        }
        let title = role == "Eyebrow" ? "──  " + text : text
        let tracking: CGFloat = role == "Eyebrow" ? 1.1 : size >= 30 ? -size * 0.03 : 0
        let run = NSMutableAttributedString(
            string: title,
            attributes: [
                .font: S.font(size, face: face, weight: weight), .foregroundColor: S.adaptiveColor(ink),
                .kern: tracking,
            ])
        if let emphasis {
            run.append(
                NSAttributedString(
                    string: emphasis,
                    attributes: [
                        .font: S.font(size, face: "italic", weight: 560), .foregroundColor: S.adaptiveColor("link"),
                        .kern: tracking,
                    ]))
        }
        #if os(macOS)
            let label = ComponentLabel(labelWithAttributedString: run)
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byWordWrapping
            label.cell?.wraps = true
        #else
            let label = UILabel()
            label.attributedText = run
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        #endif
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = center ? .center : .left
        paragraph.lineBreakMode = .byWordWrapping
        run.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: run.length))
        #if os(macOS)
            label.attributedStringValue = run
        #else
            label.attributedText = run
        #endif
        if center {

            #if os(macOS)
                label.alignment = .center
            #else
                label.textAlignment = .center
            #endif
        }
        label.sizeToContent(false)
        #if os(macOS)
            let measure = ceil(run.size().width) + 8
            if center && role != "Subtitle" && role != "Accent" { label.maximumNumberOfLines = 1 }
            if center && role != "Subtitle" && role != "Accent" { label.cell?.wraps = false }
            label.prefer(label.widthAnchor.constraint(equalToConstant: measure), 560)
        #endif
        label.setContentHuggingPriority(.init(rawValue: 255), for: .horizontal)
        label.setContentCompressionResistancePriority(.init(rawValue: 600), for: .horizontal)
        var result: APSKPlatformView = label
        if let icon, !icon.isEmpty {
            let dimension = role == "Emblem" ? 22 : size + 2
            let image = BrandImage(
                icon, CGSize(width: dimension, height: dimension), glyph: true,
                tone: role == "Caption" ? "muted" : ink)
            result = text.isEmpty ? image : BrandLayout.stack([image, label], gap: 6)
        }
        if ["Success", "Warning", "Emblem"].contains(role) {
            let surface = BrandSurface(
                role == "Success" ? "green" : role == "Emblem" ? "amber" : "warning", radius: S.radius,
                line: role == "Success" ? "greenLine" : "strong")
            surface.pin(result, horizontal: S.inset, vertical: S.panel)
            return surface
        }
        return result
    }
}
