// BackgroundPattern — graph paper, dots, stripes or a checkerboard behind a
// view's content (BUILD_PLAN C5, survey row 43; Crystal
// `UI::Effects::BackgroundPattern`). One tile is described once as a Core
// Graphics pattern and repeated by a pattern color on a layer behind the
// content, the way the web repeats a CSS gradient with `background-size`.
// Nothing moves, so nothing runs per frame.

import Foundation
import QuartzCore

/// A repeating pattern drawn behind the host's content.
public final class APSKBackgroundPattern: APSKEffect {
    /// The pattern's shape; raw values match Crystal's
    /// `UI::Effects::BackgroundPattern::Shape`.
    public enum Shape: Int32 {
        case grid = 0, dots, stripes, checkerboard
    }

    public let shape: Shape
    public let cellSize: CGFloat
    public let markWidth: CGFloat
    public let ink: CGColor
    /// Whether "down" on screen is +y in the host layer's space (UIKit
    /// layers; AppKit layers are bottom-up).
    public let isTopDown: Bool

    public private(set) var patternLayer: CALayer?
    private let follower = APSKEffectLayerFollower()

    public init(shape: Shape, cellSize: CGFloat, markWidth: CGFloat, ink: CGColor, isTopDown: Bool) {
        self.shape = shape
        self.cellSize = cellSize
        self.markWidth = markWidth
        self.ink = ink
        self.isTopDown = isTopDown
    }

    public func attach(to layer: CALayer) {
        let tiled = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: tiled)
        tiled.backgroundColor = APSKBackgroundPattern.patternColor(tile: tile())
        tiled.cornerRadius = layer.cornerRadius
        tiled.cornerCurve = layer.cornerCurve
        tiled.masksToBounds = layer.cornerRadius > 0
        tiled.zPosition = -1
        follower.add(tiled, to: layer)
        // Behind the host's own sublayers: the content draws over it.
        tiled.removeFromSuperlayer()
        layer.insertSublayer(tiled, at: 0)
        patternLayer = tiled
    }

    public func detach() {
        follower.removeAll()
        patternLayer?.removeFromSuperlayer()
        patternLayer = nil
    }

    /// Static: a Reduce Motion change leaves it as it is.
    public func reduceMotionDidChange(on layer: CALayer) {}

    /// The tile: its size and how it draws itself into a context whose
    /// origin is the tile's top-left corner on screen.
    public struct Tile {
        public let size: CGSize
        public let draw: (CGContext) -> Void
    }

    /// The tile for this pattern, in the host layer's coordinate direction.
    public func tile() -> Tile {
        let cell = cellSize
        let mark = markWidth
        let color = ink
        let topDown = isTopDown
        switch shape {
        case .grid:
            let size = CGSize(width: cell, height: cell)
            return Tile(size: size) { context in
                context.setFillColor(color)
                // A line along the top edge and one along the left edge of
                // every cell. Both are filled whole, so the corner where they
                // cross is darker, as where the two CSS gradients overlap.
                let topY: CGFloat = topDown ? 0 : cell - mark
                context.fill(CGRect(x: 0, y: topY, width: cell, height: mark))
                context.fill(CGRect(x: 0, y: 0, width: mark, height: cell))
            }
        case .dots:
            let size = CGSize(width: cell, height: cell)
            return Tile(size: size) { context in
                context.setFillColor(color)
                context.fillEllipse(in: CGRect(x: (cell - mark) / 2, y: (cell - mark) / 2, width: mark, height: mark))
            }
        case .stripes:
            // CSS `repeating-linear-gradient(45deg, ink 0 mark, transparent
            // mark cell)`: bands running from top left to bottom right on
            // screen, one every `cell` measured across them.
            let side = cell * 2.0.squareRoot()
            let size = CGSize(width: side, height: side)
            return Tile(size: size) { context in
                context.setStrokeColor(color)
                context.setLineWidth(mark)
                context.setLineCap(.butt)
                for step in -2...2 {
                    let offset = 2.0.squareRoot() * (CGFloat(step) * cell + mark / 2)
                    // Screen "down-right" is (1, 1) top-down and (1, -1)
                    // bottom-up.
                    if topDown {
                        context.move(to: CGPoint(x: -side, y: -side - offset))
                        context.addLine(to: CGPoint(x: 2 * side, y: 2 * side - offset))
                    } else {
                        context.move(to: CGPoint(x: -side, y: 2 * side + offset))
                        context.addLine(to: CGPoint(x: 2 * side, y: -side + offset))
                    }
                }
                context.strokePath()
            }
        case .checkerboard:
            let size = CGSize(width: cell * 2, height: cell * 2)
            return Tile(size: size) { context in
                context.setFillColor(color)
                // The CSS conic gradient fills the top-right and bottom-left
                // cells of each 2 x 2 tile.
                let topY: CGFloat = topDown ? 0 : cell
                let bottomY: CGFloat = topDown ? cell : 0
                context.fill(CGRect(x: cell, y: topY, width: cell, height: cell))
                context.fill(CGRect(x: 0, y: bottomY, width: cell, height: cell))
            }
        }
    }

    /// A pattern color that repeats `tile`. Core Animation draws it when it
    /// renders the layer; the tile is described once.
    static func patternColor(tile: Tile) -> CGColor? {
        let box = APSKPatternTileBox(tile: tile)
        var callbacks = CGPatternCallbacks(
            version: 0,
            drawPattern: { info, context in
                guard let info else { return }
                let box = Unmanaged<APSKPatternTileBox>.fromOpaque(info).takeUnretainedValue()
                box.tile.draw(context)
            },
            releaseInfo: { info in
                guard let info else { return }
                Unmanaged<APSKPatternTileBox>.fromOpaque(info).release()
            }
        )
        guard let pattern = CGPattern(
            info: Unmanaged.passRetained(box).toOpaque(),
            bounds: CGRect(origin: .zero, size: tile.size),
            matrix: .identity,
            xStep: tile.size.width,
            yStep: tile.size.height,
            tiling: .constantSpacing,
            isColored: true,
            callbacks: &callbacks
        ), let space = CGColorSpace(patternBaseSpace: nil) else { return nil }
        var alpha: CGFloat = 1
        return CGColor(patternSpace: space, pattern: pattern, components: &alpha)
    }
}

/// Holds a tile for the pattern's C callbacks.
final class APSKPatternTileBox {
    let tile: APSKBackgroundPattern.Tile

    init(tile: APSKBackgroundPattern.Tile) {
        self.tile = tile
    }
}

/// Attaches the background pattern. `shape` is a Shape raw value; sizes are
/// points; the ink is RGBA. Main thread only.
@_cdecl("apsk_effect_background_pattern_attach")
public func apskEffectBackgroundPatternAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ shape: Int32,
    _ cellSize: Double,
    _ markWidth: Double,
    _ r: Double, _ g: Double, _ b: Double, _ a: Double
) {
    let layer = APSKEffectHost.layer(from: layerPointer)
    let effect = APSKBackgroundPattern(
        shape: APSKBackgroundPattern.Shape(rawValue: shape) ?? .grid,
        cellSize: CGFloat(cellSize),
        markWidth: CGFloat(markWidth),
        ink: CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, a])!,
        isTopDown: layer.isGeometryFlipped || APSKEffectPlatformGeometry.layersAreTopDown
    )
    APSKEffectHost.attach(effect, named: "background-pattern", to: layer)
}
