import CoreText

#if os(macOS)
    import AppKit
    typealias ControlColor = NSColor
    typealias ControlFont = NSFont
    typealias ControlImage = NSImage
    typealias NativeButton = NSButton
    typealias NativeStack = NSStackView
    typealias NativeLabel = NSTextField
    typealias NativeScroll = NSScrollView
#else
    import UIKit
    typealias ControlColor = UIColor
    typealias ControlFont = UIFont
    typealias ControlImage = UIImage
    typealias NativeButton = UIButton
    typealias NativeStack = UIStackView
    typealias NativeLabel = UILabel
    typealias NativeScroll = UIScrollView
#endif

// Only the properties of the current public view cross this boundary.
// Child handles are mounted by the platform visitor before the parent.
struct ComponentOptions: Decodable {
    let kind, role: String
    let identity, name, hint, text, icon, image, badge, emphasis, style, placeholder, error, message,
        alignment: String?
    let labels, icons: [String]?
    let gap, index, columns, limit: Int?
    let flexible, fill: Bool
    let folded, checked, equal, visible, bar, vertical, sidebar, disabled, destructive: Bool?
    let minimum, maximum, step, value, spacing, rowSpacing: CGFloat?
}

@MainActor enum ComponentStyle {
    #if os(macOS)
        static let compact = false
    #else
        static let compact = true
    #endif
    // A host can sample the same controls at a named appearance and
    // content size. Ordinary windows inherit their platform environment.
    static var appearance: Bool?
    static var typeScale: CGFloat?
    static var dark: Bool {
        if let appearance { return appearance }
        #if os(macOS)
            return NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        #else
            return UITraitCollection.current.userInterfaceStyle == .dark
        #endif
    }
    static var scale: CGFloat {
        if let typeScale { return typeScale }
        #if os(macOS)
            return max(1, NSFont.preferredFont(forTextStyle: .body).pointSize / 13)
        #else
            return UIFontMetrics(forTextStyle: .body).scaledValue(for: 17) / 17
        #endif
    }
    static var reduced: Bool {
        #if os(macOS)
            return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
            return UIAccessibility.isReduceMotionEnabled
        #endif
    }
    static func time(_ role: String) -> Double {
        NativeTheme.current?.durations?[reduced && !["busy", "success"].contains(role) ? "reduced" : role]
            ?? 0
    }
    static func color(_ key: String) -> ControlColor {
        guard let pair = NativeTheme.current?.componentPalette?[key], pair.count == 2,
            let value = UInt32(pair[dark ? 1 : 0], radix: 16)
        else { return .clear }
        return ControlColor(
            red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1)
    }
    static func space(_ index: Int) -> CGFloat {
        guard let steps = NativeTheme.current?.steps, steps.indices.contains(index) else { return 0 }
        return steps[index]
    }
    static var radius: CGFloat { NativeTheme.current?.fieldRadius ?? 0 }
    static var inset: CGFloat { space(4) }
    static var panel: CGFloat { space(3) }
    static var section: CGFloat { space(6) }
    static var small: CGFloat { space(2) }
    static var fieldHeight: CGFloat { max(44, ceil(24 + 18 * scale)) }
    private static var fonts = [String: ControlFont]()
    private static var faces = [String: CTFontDescriptor]()
    static func font(_ size: CGFloat = 14, face: String = "body", weight: Int = 675) -> ControlFont {
        let point = size * scale
        if face == "mono" { return .monospacedSystemFont(ofSize: point, weight: .semibold) }
        let family =
            (face == "body" ? NativeTheme.current?.interfaceFace : NativeTheme.current?.displayFace) ?? ""
        let file = family + (face == "italic" ? "-Italic" : "-Variable")
        let key = "\(file)-\(point)-\(weight)"
        if let cached = fonts[key] { return cached }
        if faces[file] == nil, let url = Bundle.main.url(forResource: file, withExtension: "woff2"),
            let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        {
            faces[file] = descriptors.first
        }
        guard let base = faces[file] else {
            return ControlFont(name: family, size: point) ?? .systemFont(ofSize: point)
        }
        let variant = CTFontDescriptorCreateCopyWithVariation(base, 0x7767_6874 as NSNumber, CGFloat(weight))
        let result = CTFontCreateWithFontDescriptor(variant, point, nil) as ControlFont
        fonts[key] = result
        return result
    }
    static var context: CGContext? {
        #if os(macOS)
            return NSGraphicsContext.current?.cgContext
        #else
            return UIGraphicsGetCurrentContext()
        #endif
    }
    static func drawGlyph(_ key: String, in rect: CGRect, tint: ControlColor, context: CGContext) {
        guard let symbol = APSKIconName(rawValue: key) else { return }
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / APSKIcons.gridSize, y: rect.height / APSKIcons.gridSize)
        context.setStrokeColor(tint.cgColor)
        context.setFillColor(tint.cgColor)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.setLineWidth(APSKIcons.strokeWidth)
        for element in APSKIcons.glyph(symbol).elements {
            context.addPath(element.path)
            if element.role.isStroked { context.strokePath() } else { context.fillPath() }
        }
        context.restoreGState()
    }
    static func shape(
        _ rect: CGRect, fill: String, radius: CGFloat, line: String = "", focused: Bool = false,
        dashed: Bool = false
    ) {
        guard let ctx = context else { return }
        ctx.saveGState()
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.clip()
        let first = color(fill)
        let end = color(fill + "End")
        if end.cgColor.alpha > 0,
            let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [first.cgColor, end.cgColor] as CFArray, locations: nil)
        {
            ctx.drawLinearGradient(
                gradient, start: rect.origin,
                end: CGPoint(x: rect.minX + (dark ? 0 : rect.width * 0.4), y: rect.maxY),
                options: [.drawsAfterEndLocation])
        } else {
            ctx.setFillColor(first.cgColor)
            ctx.fill(rect)
        }
        if !line.isEmpty || focused {
            if dashed { ctx.setLineDash(phase: 0, lengths: [3, 3]) }
            ctx.setStrokeColor(color(focused ? "accent" : line).cgColor)
            ctx.addPath(path)
            ctx.setLineWidth(focused ? 3 : 2)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }
    static func resource(_ file: String) -> ControlImage? {
        let name = (file as NSString).deletingPathExtension
        for candidate in dark ? [name + "-dark", name] : [name] {
            #if os(macOS)
                if let url = Bundle.main.url(forResource: candidate, withExtension: "svg"),
                    let image = NSImage(contentsOf: url)
                {
                    return image
                }
            #else
                if let image = UIImage(named: candidate) { return image }
            #endif
        }
        return nil
    }
}

extension APSKPlatformView {
    var componentLayer: CALayer {
        #if os(macOS)
            wantsLayer = true
            return layer!
        #else
            return layer
        #endif
    }
    func redrawComponent() {
        #if os(macOS)
            needsDisplay = true
        #else
            setNeedsDisplay()
        #endif
    }
    var componentID: String {
        get {
            #if os(macOS)
                return identifier?.rawValue ?? ""
            #else
                return accessibilityIdentifier ?? ""
            #endif
        }
        set {
            #if os(macOS)
                identifier = NSUserInterfaceItemIdentifier(newValue)
            #else
                accessibilityIdentifier = newValue
            #endif
        }
    }
    func accessible(_ title: String?, hint: String? = nil) {
        #if os(macOS)
            if let title { setAccessibilityLabel(title) }
            if let hint { setAccessibilityHelp(hint) }
        #else
            if let title { accessibilityLabel = title }
            if let hint { accessibilityHint = hint }
        #endif
    }
    func findComponent(_ id: String) -> APSKPlatformView? {
        if componentID == id { return self }
        for child in subviews { if let match = child.findComponent(id) { return match } }
        return nil
    }
    func pin(_ child: APSKPlatformView, horizontal: CGFloat = 0, vertical: CGFloat = 0) {
        child.translatesAutoresizingMaskIntoConstraints = false
        addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontal),
            child.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontal),
            child.topAnchor.constraint(equalTo: topAnchor, constant: vertical),
            child.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -vertical),
        ])
    }
    func prefer(_ constraint: NSLayoutConstraint, _ priority: Float = 750) {
        constraint.priority = .init(rawValue: priority)
        constraint.isActive = true
    }
    func sizeToContent(_ axis: Bool = true, priority: Float = 760) {
        setContentHuggingPriority(.init(rawValue: priority), for: axis ? .horizontal : .vertical)
        setContentCompressionResistancePriority(
            .init(rawValue: priority), for: axis ? .horizontal : .vertical)
    }
}
