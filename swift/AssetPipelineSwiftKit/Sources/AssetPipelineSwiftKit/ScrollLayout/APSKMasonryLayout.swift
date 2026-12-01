// APSKMasonryLayout — the masonry grid of wave C7 (survey row 03): a SwiftUI
// `Layout` that puts each cell, in order, into the shortest of
// `columnCount` columns (`APSKMasonryPlacement`, the same rule as
// `UI::MasonryPlacement`). Shared by macOS and iOS.
//
// Placement runs only when the cells or the width change: the cache keeps
// the last width and cell heights with the frames they produced, and a
// layout pass with the same width and heights reuses them.

import SwiftUI

@available(iOS 16.0, macOS 13.0, *)
public struct APSKMasonryLayout: Layout {
    public let columnCount: Int
    public let columnSpacing: CGFloat
    public let rowSpacing: CGFloat

    public init(columnCount: Int, columnSpacing: CGFloat, rowSpacing: CGFloat) {
        self.columnCount = max(columnCount, 1)
        self.columnSpacing = columnSpacing
        self.rowSpacing = rowSpacing
    }

    /// The last placement, reused while the width and the cell heights stay
    /// the same.
    public struct Cache {
        var width: CGFloat = -1
        var heights: [Double] = []
        var frames: [CGRect] = []
        var height: CGFloat = 0
        /// How many times the shortest-column rule ran (tests read it).
        public internal(set) var placementCount = 0
    }

    public func makeCache(subviews: Subviews) -> Cache { Cache() }

    /// SwiftUI calls this when the cells change; the next pass compares the
    /// heights, so there is nothing to drop here.
    public func updateCache(_ cache: inout Cache, subviews: Subviews) {}

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.width ?? idealWidth(subviews: subviews)
        place(width: width, subviews: subviews, cache: &cache)
        return CGSize(width: width, height: cache.height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        place(width: bounds.width, subviews: subviews, cache: &cache)
        for (index, subview) in subviews.enumerated() where index < cache.frames.count {
            let frame = cache.frames[index]
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading,
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func columnWidth(for width: CGFloat) -> CGFloat {
        max((width - columnSpacing * CGFloat(columnCount - 1)) / CGFloat(columnCount), 0)
    }

    private func idealWidth(subviews: Subviews) -> CGFloat {
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest * CGFloat(columnCount) + columnSpacing * CGFloat(columnCount - 1)
    }

    private func place(width: CGFloat, subviews: Subviews, cache: inout Cache) {
        let cellWidth = columnWidth(for: width)
        let heights = subviews.map {
            Double($0.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height)
        }
        if cache.width == width && cache.heights == heights { return }
        // The rule cannot throw here: columnCount is at least 1 (init).
        guard let placement = try? APSKMasonryPlacement.frames(
            heights: heights, width: Double(width), columnCount: columnCount,
            columnSpacing: Double(columnSpacing), rowSpacing: Double(rowSpacing)
        ) else { return }
        cache.width = width
        cache.heights = heights
        cache.frames = placement.frames
        cache.height = CGFloat(placement.height)
        cache.placementCount += 1
    }
}
