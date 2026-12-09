// APSKSurfaceDrawing.swift — the gradient and shadow drawing surfaces share.
//
// The lit button (`LitButton.swift`) and a view's surface style
// (`SurfaceStyle.swift`) build their looks from the same three pieces:
//
//   - a gradient layer along a line on screen;
//   - a shadow outside a rounded shape, as a shadow path on a layer;
//   - a shadow inside a rounded shape: for a surface style, the layer shadow
//     of a ring around the shape (`innerShadowCaster`), which Core Animation
//     renders with no bitmap of ours; for the lit button's small fixed
//     sizes, an image rendered once (`innerShadowImage`).
//
// Each piece is sized from its host's frame and drawn once for that size. A
// change of state then assigns colors, opacity or contents; nothing here is
// drawn per frame.

import CoreGraphics
import Foundation
import QuartzCore

public enum APSKSurfaceDrawing {
    /// A rounded rectangle, with the radius fitted to the rectangle.
    public static func shapePath(in rect: CGRect, radius: CGFloat) -> CGPath {
        let fitted = max(0, min(radius, min(rect.width, rect.height) / 2))
        return CGPath(roundedRect: rect, cornerWidth: fitted, cornerHeight: fitted, transform: nil)
    }

    /// The ring whose shadow is an inner shadow: a rectangle `reach` points
    /// past the surface with the rounded surface cut out (even-odd).
    public static func insetRing(in local: CGRect, radius: CGFloat, reach: CGFloat = 20) -> CGPath {
        let ring = CGMutablePath()
        ring.addRect(local.insetBy(dx: -reach, dy: -reach))
        ring.addPath(CGPath(roundedRect: local, cornerWidth: radius, cornerHeight: radius, transform: nil))
        return ring
    }

    /// The start and end of a gradient line in a layer's unit coordinates,
    /// for an angle counted as CSS does: 0 runs bottom to top on screen, 90
    /// left to right, 180 top to bottom. `yDown` is whether +y points down
    /// in the layer (`APSKEffectGeometry.isYDown`).
    public static func gradientLine(angleDegrees: Double, yDown: Bool) -> (start: CGPoint, end: CGPoint) {
        let radians = angleDegrees * .pi / 180
        let across = CGFloat(sin(radians)) / 2
        // Toward the top of the screen: -y in a y-down layer.
        let up = CGFloat(cos(radians)) / 2 * (yDown ? -1 : 1)
        return (CGPoint(x: 0.5 - across, y: 0.5 - up), CGPoint(x: 0.5 + across, y: 0.5 + up))
    }

    /// The shadow path whose shadow is an inner shadow: the rectangle `reach`
    /// points past the surface, traced against the rounded surface inside it,
    /// so the non-zero rule a layer's `shadowPath` is filled with leaves the
    /// surface itself out. Clipped to the surface, the ring's shadow is the
    /// inner shadow; Core Animation draws it from the path alone, at any size,
    /// with no image.
    public static func innerShadowCaster(in local: CGRect, radius: CGFloat, reach: CGFloat) -> CGPath {
        let outer = local.insetBy(dx: -reach, dy: -reach)
        let ring = CGMutablePath()
        ring.move(to: CGPoint(x: outer.minX, y: outer.minY))
        ring.addLine(to: CGPoint(x: outer.minX, y: outer.maxY))
        ring.addLine(to: CGPoint(x: outer.maxX, y: outer.maxY))
        ring.addLine(to: CGPoint(x: outer.maxX, y: outer.minY))
        ring.closeSubpath()
        ring.addPath(shapePath(in: local, radius: radius))
        return ring
    }

    /// What one rendered inner shadow depends on.
    public struct InnerShadowKey: Hashable {
        public let width: CGFloat
        public let height: CGFloat
        public let radius: CGFloat
        public let scale: CGFloat
        public let offsetX: CGFloat
        public let offsetY: CGFloat
        public let shadowRadius: CGFloat
        public let colorComponents: [CGFloat]
    }

    /// Rendered inner shadows (the lit button's). Main thread only.
    public static var innerShadowCache: [InnerShadowKey: CGImage] = [:]

    /// The inner shadow alone (not the ring that casts it) for a surface of
    /// `size` with `radius` corners, at `scale` pixels per point. `offset`
    /// is in points on screen: +x right, +y down. `shadowRadius` is a Core
    /// Animation shadow radius in points. The image reads top row first as
    /// seen on screen, which is how a layer shows its contents whether or
    /// not its coordinates are flipped, so one image serves both.
    ///
    /// Core Graphics takes a blur in pixels where Core Animation takes a
    /// shadow radius in points: a layer shadow of radius r draws as a Core
    /// Graphics shadow of blur 2 r x scale, offset in pixels. The pixel test
    /// (`LitButtonShadowPixelTests`) holds the two to one level per channel.
    public static func innerShadowImage(size: CGSize, radius: CGFloat, scale: CGFloat,
                                        offset: CGSize, shadowRadius: CGFloat, color: CGColor) -> CGImage? {
        let key = InnerShadowKey(width: size.width, height: size.height, radius: radius, scale: scale,
                                 offsetX: offset.width, offsetY: offset.height, shadowRadius: shadowRadius,
                                 colorComponents: color.components ?? [])
        if let known = innerShadowCache[key] { return known }
        let width = Int((size.width * scale).rounded(.up))
        let height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        // Draw the ring far off the canvas and move only its shadow back:
        // the image holds the shadow, not the ring. The context is y-up, so
        // "down on screen" is -y.
        let away: CGFloat = 10_000
        context.setShadow(offset: CGSize(width: offset.width * scale, height: (-offset.height - away) * scale),
                          blur: 2 * shadowRadius * scale,
                          color: color)
        context.translateBy(x: 0, y: away)
        let reach = max(20, 2 * shadowRadius + abs(offset.width) + abs(offset.height) + 2)
        context.addPath(insetRing(in: CGRect(origin: .zero, size: size), radius: radius, reach: reach))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fillPath(using: .evenOdd)
        guard let image = context.makeImage() else { return nil }
        if innerShadowCache.count >= 64 { innerShadowCache.removeAll() }
        innerShadowCache[key] = image
        return image
    }
}
