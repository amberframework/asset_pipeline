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
    /// Whether "down" on screen is +y in the clip layer's space: true on
    /// UIKit, false on AppKit (the clip cancels a flipped host, see
    /// `attach`). It sets only where the tiles start, never how a tile draws.
    public let isTopDown: Bool

    /// The layer behind the content that clips the tiles to the host's
    /// bounds and corners.
    public private(set) var clipLayer: CALayer?
    /// The layer the pattern color fills: a whole number of tiles tall, its
    /// top edge on the host's top edge, so the tiles start at the top left
    /// as CSS starts them (`background-position: 0 0`).
    public private(set) var patternLayer: CALayer?
    private let follower = APSKEffectLayerFollower()
    private var boundsObservation: NSKeyValueObservation?

    public init(shape: Shape, cellSize: CGFloat, markWidth: CGFloat, ink: CGColor, isTopDown: Bool) {
        self.shape = shape
        self.cellSize = cellSize
        self.markWidth = markWidth
        self.ink = ink
        self.isTopDown = isTopDown
    }

    deinit {
        boundsObservation?.invalidate()
    }

    public func attach(to layer: CALayer) {
        let clip = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: clip)
        clip.cornerRadius = layer.cornerRadius
        clip.cornerCurve = layer.cornerCurve
        clip.masksToBounds = true
        clip.zPosition = -1
        // On AppKit a flipped host flips everything under it, the pattern
        // color included; flipping the clip again puts the tiles back in the
        // window's own y-up space.
        clip.isGeometryFlipped = !APSKEffectPlatformGeometry.layersAreTopDown && layer.isGeometryFlipped
        let tiled = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: tiled)
        let tile = tile()
        tiled.backgroundColor = APSKBackgroundPattern.patternColor(tile: tile)
        clip.addSublayer(tiled)
        follower.add(clip, to: layer)
        // Behind the host's own sublayers: the content draws over it.
        clip.removeFromSuperlayer()
        layer.insertSublayer(clip, at: 0)
        clipLayer = clip
        patternLayer = tiled
        let tileSize = tile.size
        layOut(tiled, in: clip.bounds, tileSize: tileSize)
        boundsObservation = clip.observe(\.bounds, options: [.new]) { [weak self, weak tiled] observedClip, _ in
            guard let self, let tiled else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.layOut(tiled, in: observedClip.bounds, tileSize: tileSize)
            CATransaction.commit()
        }
    }

    /// Sizes the pattern layer to whole tiles and puts its top edge on the
    /// clip's top edge. Core Animation starts a pattern color at the layer's
    /// origin, so whole tiles put a tile boundary on the top edge whichever
    /// corner that origin is.
    func layOut(_ tiled: CALayer, in bounds: CGRect, tileSize: CGSize) {
        let height = (bounds.height / tileSize.height).rounded(.up) * tileSize.height
        let width = (bounds.width / tileSize.width).rounded(.up) * tileSize.width
        let top = isTopDown ? bounds.minY : bounds.maxY - height
        tiled.frame = CGRect(x: bounds.minX, y: top, width: width, height: height)
    }

    public func detach() {
        boundsObservation?.invalidate()
        boundsObservation = nil
        follower.removeAll()
        clipLayer?.removeFromSuperlayer()
        clipLayer = nil
        patternLayer = nil
    }

    /// Static: a Reduce Motion change leaves it as it is.
    public func reduceMotionDidChange(on layer: CALayer) {}

    /// The tile: its size and how it draws itself. Core Animation draws a
    /// pattern color in Core Graphics' own space on AppKit and UIKit alike:
    /// y up, the origin at the tile's bottom-left corner on screen (seen in
    /// the window-server captures of both). Every tile draws in that space.
    public struct Tile {
        public let size: CGSize
        public let draw: (CGContext) -> Void
    }

    /// The tile for this pattern, y up.
    public func tile() -> Tile {
        let cell = cellSize
        let mark = markWidth
        let color = ink
        switch shape {
        case .grid:
            let size = CGSize(width: cell, height: cell)
            return Tile(size: size) { context in
                context.setFillColor(color)
                // A line along the top edge and one along the left edge of
                // every cell. Both are filled whole, so the corner where they
                // cross is darker, as where the two CSS gradients overlap.
                context.fill(CGRect(x: 0, y: cell - mark, width: cell, height: mark))
                context.fill(CGRect(x: 0, y: 0, width: mark, height: cell))
            }
        case .dots:
            let size = CGSize(width: cell, height: cell)
            return Tile(size: size) { context in
                context.setFillColor(color)
                context.fillEllipse(in: CGRect(x: (cell - mark) / 2, y: (cell - mark) / 2, width: mark, height: mark))
            }
        case .stripes:
            // CSS draws the stripes in a tile of the same size with
            // `repeating-linear-gradient(45deg, ink 0 mark, transparent mark
            // cell)`: the gradient runs toward the top right from the tile's
            // bottom-left corner, so the bands run from top left to bottom
            // right, one every `cell` measured along the gradient. A band's
            // center line is x + y = sqrt(2) * (k * cell + mark / 2).
            let side = cell * 2.0.squareRoot()
            let size = CGSize(width: side, height: side)
            return Tile(size: size) { context in
                context.setStrokeColor(color)
                context.setLineWidth(mark)
                context.setLineCap(.butt)
                for step in -2...2 {
                    let offset = 2.0.squareRoot() * (CGFloat(step) * cell + mark / 2)
                    // From (-side, offset + side) to (2 side, offset - 2 side):
                    // x + y = offset all along.
                    context.move(to: CGPoint(x: -side, y: offset + side))
                    context.addLine(to: CGPoint(x: 2 * side, y: offset - 2 * side))
                }
                context.strokePath()
            }
        case .checkerboard:
            let size = CGSize(width: cell * 2, height: cell * 2)
            return Tile(size: size) { context in
                context.setFillColor(color)
                // The CSS conic gradient fills the top-right and bottom-left
                // cells of each 2 x 2 tile.
                context.fill(CGRect(x: cell, y: cell, width: cell, height: cell))
                context.fill(CGRect(x: 0, y: 0, width: cell, height: cell))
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
        isTopDown: APSKEffectPlatformGeometry.layersAreTopDown
    )
    APSKEffectHost.attach(effect, named: "background-pattern", to: layer)
}
