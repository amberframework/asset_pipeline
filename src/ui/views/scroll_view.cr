# Single-axis or two-axis scrolling viewport wrapping a content view.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # A scrollable container for a single child view tree.
  #
  # Wraps content that may exceed the visible area, allowing
  # the user to scroll horizontally, vertically, or both.
  class ScrollView < View
    # The content view (typically a stack)
    property content : View? = nil

    # Whether horizontal scrolling is enabled
    property scroll_horizontal : Bool = false

    # Whether vertical scrolling is enabled
    property scroll_vertical : Bool = true

    # Whether scroll indicators are shown
    property shows_indicators : Bool = true

    # Fixed viewport width in points (0 = unconstrained; the scroll view
    # expands to fill its parent stack along this axis).  Set to a non-zero
    # value when the scroll view must have an explicit width constraint —
    # typically always required when embedding in an NSStackView /
    # UIStackView, because the stack cannot infer the scroll view's preferred
    # cross-axis size from its content alone.
    property frame_width : Float64 = 0.0

    # Fixed viewport height in points (0 = unconstrained).  Always set when
    # embedding in a vertical NSStackView / UIStackView: without an explicit
    # height the stack collapses the scroll view to zero height.
    property frame_height : Float64 = 0.0

    # How the scroll view comes to rest after a scroll (row 39). Each child of
    # the content stack is a snap point.
    property snap : ScrollSnap = ScrollSnap::None

    # Which edge of each child lands on the snap point.
    property snap_align : ScrollSnapAlign = ScrollSnapAlign::Start

    # Moves the snap point in from the viewport edges (CSS `scroll-padding`,
    # row 69). It changes where snapping rests, not where content is laid out.
    property scroll_padding : EdgeInsets = EdgeInsets.new

    # A large title above the content that collapses as it scrolls (row 25).
    property collapsing_header : CollapsingHeader? = nil

    # The snap rule for a viewport of *viewport_length* points along the
    # scroll axis (vertical unless the view scrolls only sideways).
    def snap_target(viewport_length : Float64) : ScrollSnapTarget
      if scroll_horizontal && !scroll_vertical
        ScrollSnapTarget.new(snap, snap_align, viewport_length, scroll_padding.leading, scroll_padding.trailing)
      else
        ScrollSnapTarget.new(snap, snap_align, viewport_length, scroll_padding.top, scroll_padding.bottom)
      end
    end

    def initialize(@content : View? = nil)
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
