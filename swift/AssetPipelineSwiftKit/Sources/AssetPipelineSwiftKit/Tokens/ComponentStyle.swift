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

// Decode through a wider integer so Foundation cannot discard the key
// when a negative or oversized value fails unsigned conversion.
@propertyWrapper struct UnsignedOption<Value: FixedWidthInteger & UnsignedInteger>: Decodable, Equatable {
    var wrappedValue: Value?

    init(wrappedValue: Value?) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws {
        let input = try decoder.singleValueContainer()
        guard let value = Value(exactly: try input.decode(Int64.self)) else {
            throw DecodingError.dataCorruptedError(in: input, debugDescription: "Expected \(Value.self) in 0...\(Value.max).")
        }
        wrappedValue = value
    }
}

private extension KeyedDecodingContainer {
    func decode<T>(_ type: UnsignedOption<T>.Type, forKey key: Key) throws -> UnsignedOption<T> {
        try decodeIfPresent(type, forKey: key) ?? UnsignedOption(wrappedValue: nil)
    }
}

// Only the properties of the current public view cross this boundary.
// Child handles are mounted by the platform visitor before the parent.
struct ComponentOptions: Decodable, Equatable {
    var kind, role: String
    var identity, name, hint, text, icon, image, badge, emphasis, style, placeholder, error, message,
        alignment: String?
    var labels, icons: [String]?
    @UnsignedOption var gap: UInt8?
    @UnsignedOption var columns: UInt8?
    @UnsignedOption var index: UInt16?
    @UnsignedOption var limit: UInt16?
    var flexible, fill: Bool
    var folded, checked, equal, visible, bar, vertical, sidebar, disabled, secure, editable, destructive: Bool?
    var minimum, maximum, step, value, spacing, rowSpacing: CGFloat?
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
        let key = reduced && !["busy", "success"].contains(role) ? "reduced" : role
        return max(0, NativeTheme.current?.durations?[key] ?? 0)
    }
    static func color(_ key: String) -> ControlColor {
        if let appearance { return resolve(key, dark: appearance) }
        return adaptiveColor(key)
    }
    static func adaptiveColor(_ key: String) -> ControlColor {
        guard let pair = NativeTheme.current?.componentPalette?[key], pair.count == 2 else { return .clear }
        if let cached = colors.object(forKey: key as NSString) { return cached }
        let light = resolve(key, dark: false)
        let night = resolve(key, dark: true)
        #if os(macOS)
            let color = NSColor(name: nil) { look in
                look.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : light
            }
        #else
            let color = UIColor { traits in traits.userInterfaceStyle == .dark ? night : light }
        #endif
        colors.setObject(color, forKey: key as NSString)
        return color
    }
    private static func cache<Value: AnyObject>(_ count: UInt8) -> NSCache<NSString, Value> {
        let cache = NSCache<NSString, Value>()
        cache.countLimit = Int(count)
        return cache
    }
    static let colors: NSCache<NSString, ControlColor> = cache(96)
    static let fonts: NSCache<NSString, ControlFont> = cache(128)
    static let faces: NSCache<NSString, CTFontDescriptor> = cache(12)

    static func resetTheme() {
        colors.removeAllObjects()
        fonts.removeAllObjects()
        faces.removeAllObjects()
    }
    static func resolve(_ key: String, dark: Bool) -> ControlColor {
        guard let pair = NativeTheme.current?.componentPalette?[key], pair.count == 2,
            let value = UInt32(pair[dark ? 1 : 0], radix: 16)
        else { return .clear }
        return ControlColor(
            red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1)
    }
    static func space(_ step: UInt8) -> CGFloat {
        let index = Int(step)
        guard let steps = NativeTheme.current?.steps, steps.indices.contains(index) else { return 0 }
        return steps[index]
    }
    static var radius: CGFloat { NativeTheme.current?.fieldRadius ?? 0 }
    static var inset: CGFloat { space(4) }
    static var panel: CGFloat { space(3) }
    static var section: CGFloat { space(6) }
    static var small: CGFloat { space(2) }
    static var fieldHeight: CGFloat { max(44, ceil(24 + 18 * scale)) }
    static func font(_ size: CGFloat = 14, face: String = "body", weight: UInt16 = 675) -> ControlFont {
        let point = size * scale
        if face == "mono" { return .monospacedSystemFont(ofSize: point, weight: .semibold) }
        let family =
            (face == "body" ? NativeTheme.current?.interfaceFace : NativeTheme.current?.displayFace) ?? ""
        let file = family + (face == "italic" ? "-Italic" : "-Variable")
        let key = "\(file)-\(point)-\(weight)" as NSString
        if let cached = fonts.object(forKey: key) { return cached }
        var descriptor = faces.object(forKey: file as NSString)
        if descriptor == nil, let url = Bundle.main.url(forResource: file, withExtension: "woff2"),
            let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        {
            descriptor = descriptors.first
            if let descriptor { faces.setObject(descriptor, forKey: file as NSString) }
        }
        guard let base = descriptor else {
            return ControlFont(name: family, size: point) ?? .systemFont(ofSize: point)
        }
        let variant = CTFontDescriptorCreateCopyWithVariation(base, 0x7767_6874 as NSNumber, CGFloat(weight))
        let result = CTFontCreateWithFontDescriptor(variant, point, nil) as ControlFont
        fonts.setObject(result, forKey: key)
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
    // SVG decoding and rasterization can take more than one frame. Keep a
    // bounded set of decoded bundle resources for both appearances.
    static let images: NSCache<NSString, ControlImage> = {
        let images: NSCache<NSString, ControlImage> = cache(32)
        images.totalCostLimit = 16 * 1024 * 1024
        return images
    }()
    static func resource(_ file: String) -> ControlImage? {
        let name = (file as NSString).deletingPathExtension
        if dark, let image = load(name + "-dark") { return image }
        return load(name)
    }

    static func load(_ name: String) -> ControlImage? {
        if let cached = images.object(forKey: name as NSString) { return cached }
        #if os(macOS)
            guard let url = Bundle.main.url(forResource: name, withExtension: "svg"),
                let image = NSImage(contentsOf: url) else { return nil }
        #else
            guard let image = UIImage(named: name) else { return nil }
        #endif
        return load(image, named: name)
    }

    static func load(_ image: ControlImage, named name: String) -> ControlImage {
        let size = image.size
        guard size.width > 0, size.height > 0, max(size.width, size.height) <= 256 else { return image }
        let factor = 3
        let w = Int(ceil(size.width)) * factor, h = Int(ceil(size.height)) * factor
        let rect = CGRect(origin: .zero, size: size)
        #if os(macOS)
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
            rep.size = size
            guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return image }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
            let decoded = NSImage(size: size)
            decoded.addRepresentation(rep)
        #else
            let format = UIGraphicsImageRendererFormat()
            format.scale = CGFloat(factor)
            let decoded = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: rect) }
        #endif
        images.setObject(decoded, forKey: name as NSString, cost: w * h * 4)
        return decoded
    }
}

@MainActor extension APSKPlatformView {
    var componentLayer: CALayer {
        #if os(macOS)
            if !wantsLayer { wantsLayer = true }
            if let layer { return layer }
            let backing = makeBackingLayer()
            layer = backing
            return backing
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
