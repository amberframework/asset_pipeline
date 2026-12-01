// APSKScrollLayoutRules — the layout rules of wave C7 (BUILD_PLAN "Scroll
// and grid layout"), in Swift with the same numbers as the Crystal methods
// they mirror:
//
//   APSKScrollSnapRule          UI::ScrollSnapTarget         (rows 39 and 69)
//   APSKCollapsingHeaderRule    UI::CollapsingHeader         (row 25)
//   APSKMasonryPlacement        UI::MasonryPlacement         (row 03)
//   APSKLayoutMath              UI::LayoutMath               (row 54)
//
// Foundation only: every rule is a pure function of its inputs, so the
// platform helpers (APSKScrollSnapHelper, APSKCollapsingHeaderView,
// APSKMasonryLayout) call them when a scroll ends, when the scroll offset
// moves, or when the cells or the width change. The XCTests
// (ScrollLayoutRulesTests) run the cases of spec/web/ui/layout/layout_math_spec.cr.

import Foundation

/// A rule was given an argument its Crystal twin raises `ArgumentError` for.
public enum APSKLayoutRuleError: Error, Equatable {
    case invalidArgument(String)
}

/// How a scroll view comes to rest after a scroll (`UI::ScrollSnap`).
/// The raw values are what the Crystal renderers pass.
public enum APSKScrollSnap: Int32 {
    case none = 0
    case mandatory = 1
    case proximity = 2
}

/// Which edge of each child lands on the snap point (`UI::ScrollSnapAlign`).
public enum APSKScrollSnapAlign: Int32 {
    case start = 0
    case center = 1
    case end = 2
}

/// Where a scroll view rests after a scroll stops (`UI::ScrollSnapTarget`).
/// Offsets run along the scroll axis, in points, from the content's leading
/// edge; each child is its leading edge and its length.
public struct APSKScrollSnapRule: Equatable {
    /// `UI::SCROLL_SNAP_PROXIMITY_FRACTION`: the share of the viewport within
    /// which a proximity snap still moves to its point.
    public static let proximityFraction = 0.3

    public let snap: APSKScrollSnap
    public let align: APSKScrollSnapAlign
    public let viewportLength: Double
    public let leadingPadding: Double
    public let trailingPadding: Double

    public init(snap: APSKScrollSnap, align: APSKScrollSnapAlign, viewportLength: Double,
                leadingPadding: Double = 0, trailingPadding: Double = 0) {
        self.snap = snap
        self.align = align
        self.viewportLength = viewportLength
        self.leadingPadding = leadingPadding
        self.trailingPadding = trailingPadding
    }

    /// The offset each child snaps to, clamped to the scrollable range.
    public func snapOffsets(childEdges: [(leading: Double, length: Double)], contentLength: Double) -> [Double] {
        let maximumOffset = max(contentLength - viewportLength, 0)
        return childEdges.map { edge in
            let offset: Double
            switch align {
            case .start:
                offset = edge.leading - leadingPadding
            case .center:
                offset = edge.leading + edge.length / 2
                    - (leadingPadding + (viewportLength - leadingPadding - trailingPadding) / 2)
            case .end:
                offset = edge.leading + edge.length - (viewportLength - trailingPadding)
            }
            return min(max(offset, 0), maximumOffset)
        }
    }

    /// The nearest snap offset to `restingOffset`, or `restingOffset` itself
    /// when snapping is off, there is no child, or (proximity) the nearest
    /// point is farther than `proximityFraction` of the viewport. A tie goes
    /// to the earlier child, as Crystal's `min_by?` does.
    public func targetOffset(restingOffset: Double, childEdges: [(leading: Double, length: Double)],
                             contentLength: Double) -> Double {
        if snap == .none { return restingOffset }
        let offsets = snapOffsets(childEdges: childEdges, contentLength: contentLength)
        guard let nearest = offsets.min(by: { abs($0 - restingOffset) < abs($1 - restingOffset) }) else {
            return restingOffset
        }
        if snap == .proximity && abs(nearest - restingOffset) > viewportLength * Self.proximityFraction {
            return restingOffset
        }
        return nearest
    }
}

/// The scroll-linked large title (`UI::CollapsingHeader`): it loses
/// `collapseDistance` points of height over the same scrolled distance, so
/// the content under it moves one to one with the scroll.
public struct APSKCollapsingHeaderRule: Equatable {
    public let expandedHeight: Double
    public let collapsedHeight: Double
    public let expandedTitleSize: Double
    public let collapsedTitleSize: Double

    public init(expandedHeight: Double = 152, collapsedHeight: Double = 64,
                expandedTitleSize: Double = 32, collapsedTitleSize: Double = 22) throws {
        guard collapsedHeight < expandedHeight else {
            throw APSKLayoutRuleError.invalidArgument("collapsed_height must be less than expanded_height")
        }
        self.expandedHeight = expandedHeight
        self.collapsedHeight = collapsedHeight
        self.expandedTitleSize = expandedTitleSize
        self.collapsedTitleSize = collapsedTitleSize
    }

    /// The scrolled points over which the header collapses: the height it loses.
    public var collapseDistance: Double { expandedHeight - collapsedHeight }

    /// How far the header has collapsed at `scrollOffset`, 0 (expanded) to 1 (compact).
    public func progress(at scrollOffset: Double) -> Double {
        min(max(scrollOffset / collapseDistance, 0), 1)
    }

    /// The header's height at `progress`.
    public func height(at progress: Double) -> Double {
        expandedHeight + (collapsedHeight - expandedHeight) * min(max(progress, 0), 1)
    }

    /// The title's point size at `progress`.
    public func titleSize(at progress: Double) -> Double {
        expandedTitleSize + (collapsedTitleSize - expandedTitleSize) * min(max(progress, 0), 1)
    }

    /// The scale that draws the expanded title at `titleSize(at:)`: the font
    /// stays at its expanded size, so a frame never lays the text out again.
    public func titleScale(at progress: Double) -> Double {
        titleSize(at: progress) / expandedTitleSize
    }
}

/// The shortest-column rule every native masonry layout follows
/// (`UI::MasonryPlacement`).
public enum APSKMasonryPlacement {
    /// The column each cell goes in, in order; a tie goes to the leading column.
    public static func columns(heights: [Double], columnCount: Int, spacing: Double = 0) throws -> [Int] {
        guard columnCount >= 1 else {
            throw APSKLayoutRuleError.invalidArgument("column_count must be at least 1")
        }
        var columnHeights = [Double](repeating: 0, count: columnCount)
        return heights.map { height in
            var column = 0
            for index in 1..<columnCount where columnHeights[index] < columnHeights[column] {
                column = index
            }
            columnHeights[column] += height + (columnHeights[column] > 0 ? spacing : 0)
            return column
        }
    }

    /// Each cell's frame in a masonry grid `width` points wide, plus the
    /// grid's height. Columns share the width after the column spacing; a
    /// cell sits `rowSpacing` below the one before it in its column.
    public static func frames(heights: [Double], width: Double, columnCount: Int,
                              columnSpacing: Double, rowSpacing: Double) throws -> (frames: [CGRect], height: Double) {
        let list = try columns(heights: heights, columnCount: columnCount, spacing: rowSpacing)
        let columnWidth = max((width - columnSpacing * Double(columnCount - 1)) / Double(columnCount), 0)
        var columnBottoms = [Double](repeating: 0, count: columnCount)
        var frames: [CGRect] = []
        frames.reserveCapacity(heights.count)
        for (index, column) in list.enumerated() {
            let top = columnBottoms[column] > 0 ? columnBottoms[column] + rowSpacing : 0
            frames.append(CGRect(x: Double(column) * (columnWidth + columnSpacing), y: top,
                                 width: columnWidth, height: heights[index]))
            columnBottoms[column] = top + heights[index]
        }
        return (frames, columnBottoms.max() ?? 0)
    }
}

/// CSS `round()` and `mod()` at layout time (`UI::LayoutMath`, row 54).
/// macOS and iOS compute these when they lay out, so the native story for
/// row 54 is these three functions; the renderers call the Crystal twins.
public enum APSKLayoutMath {
    /// The multiple of `step` nearest to `value`; halfway rounds up.
    public static func roundToStep(_ value: Double, step: Double) throws -> Double {
        guard step > 0 else { throw APSKLayoutRuleError.invalidArgument("step must be greater than 0") }
        return (value / step + 0.5).rounded(.down) * step
    }

    /// The remainder with the sign of `count`, so the cycle never goes negative.
    public static func cycleIndex(_ index: Int, count: Int) throws -> Int {
        guard count >= 1 else { throw APSKLayoutRuleError.invalidArgument("count must be at least 1") }
        return ((index % count) + count) % count
    }

    /// The hue in degrees for item `index` of `count` evenly spaced hues.
    public static func cycleHueDegrees(_ index: Int, count: Int) throws -> Double {
        Double(try cycleIndex(index, count: count)) * (360.0 / Double(count))
    }
}
