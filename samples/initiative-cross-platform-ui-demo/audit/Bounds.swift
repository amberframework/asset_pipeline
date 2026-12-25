import CoreGraphics

enum Bounds {
    static func contains(_ container: CGRect, _ child: CGRect?) -> Bool {
        guard let child, child.width > 0, child.height > 0, !child.isNull,
              !child.isInfinite, !container.isInfinite else { return false }
        // Coordinate conversion can differ by one floating-point unit
        // on a 3x display. This allowance is much less than a pixel.
        return container.insetBy(dx: -0.0000001, dy: -0.0000001).contains(child)
    }

    static func vertical(_ viewport: CGRect, height: CGFloat) -> CGRect {
        CGRect(x: 0, y: 0, width: viewport.width, height: max(viewport.height, height))
    }
}
