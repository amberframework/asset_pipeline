# Scroll snap and scroll padding for `UI::ScrollView` (BUILD_PLAN wave C7,
# survey rows 39 and 69).

module UI
  # How a scroll view comes to rest after a scroll ends.
  #
  # - `None`: it rests wherever the scroll stopped.
  # - `Mandatory`: it always rests with a child on a snap point
  #   (CSS `scroll-snap-type: <axis> mandatory`).
  # - `Proximity`: it snaps only when the resting position is already near a
  #   snap point (CSS `proximity`). Natively, "near" is
  #   `SCROLL_SNAP_PROXIMITY_FRACTION` of the viewport.
  enum ScrollSnap
    None
    Mandatory
    Proximity
  end

  # The share of the viewport within which a proximity snap still moves to
  # its point. Browsers pick their own; this is the native rule.
  SCROLL_SNAP_PROXIMITY_FRACTION = 0.3

  # Which edge of each child lands on the snap point
  # (CSS `scroll-snap-align`).
  enum ScrollSnapAlign
    Start
    Center
    End
  end

  # Picks where a scroll view rests, on every platform that computes the
  # target itself (macOS and iOS). The web leaves this to the browser.
  #
  # Offsets are along the scroll axis, in points. Each child is given by
  # its leading edge and its length. The scroll padding moves the snap point
  # in from the viewport's leading edge (CSS `scroll-padding`): with 10 pt of
  # padding, a start-aligned child rests 10 pt in, so a sliver of the one
  # before it stays visible.
  #
  # ```
  # rule = UI::ScrollSnapTarget.new(UI::ScrollSnap::Mandatory, UI::ScrollSnapAlign::Start,
  #   viewport_length: 400.0, leading_padding: 10.0, trailing_padding: 0.0)
  # rule.target_offset(resting_offset: 380.0, list_of_child_edges: [{0.0, 400.0}, {400.0, 400.0}], content_length: 800.0)
  # # => 390.0
  # ```
  struct ScrollSnapTarget
    getter snap : ScrollSnap
    getter align : ScrollSnapAlign
    getter viewport_length : Float64
    getter leading_padding : Float64
    getter trailing_padding : Float64

    def initialize(@snap : ScrollSnap, @align : ScrollSnapAlign, @viewport_length : Float64,
                   @leading_padding : Float64 = 0.0, @trailing_padding : Float64 = 0.0)
    end

    # The offset each child snaps to, clamped to the scrollable range.
    def list_of_snap_offsets(list_of_child_edges : Array(Tuple(Float64, Float64)), content_length : Float64) : Array(Float64)
      maximum_offset = {content_length - viewport_length, 0.0}.max
      list_of_child_edges.map do |(leading_edge, length)|
        offset = case align
                 in ScrollSnapAlign::Start
                   leading_edge - leading_padding
                 in ScrollSnapAlign::Center
                   leading_edge + length / 2.0 - (leading_padding + (viewport_length - leading_padding - trailing_padding) / 2.0)
                 in ScrollSnapAlign::End
                   leading_edge + length - (viewport_length - trailing_padding)
                 end
        offset.clamp(0.0, maximum_offset)
      end
    end

    # Where the scroll view should rest when a scroll stops at
    # *resting_offset*: the nearest snap offset, or *resting_offset* itself
    # when snapping is off, there is no child, or (proximity) the nearest
    # point is farther than `SCROLL_SNAP_PROXIMITY_FRACTION` of the viewport.
    def target_offset(resting_offset : Float64, list_of_child_edges : Array(Tuple(Float64, Float64)), content_length : Float64) : Float64
      return resting_offset if snap.none?
      list_of_offsets = list_of_snap_offsets(list_of_child_edges, content_length)
      nearest = list_of_offsets.min_by? { |offset| (offset - resting_offset).abs }
      return resting_offset unless nearest
      if snap.proximity? && (nearest - resting_offset).abs > viewport_length * SCROLL_SNAP_PROXIMITY_FRACTION
        return resting_offset
      end
      nearest
    end
  end
end
