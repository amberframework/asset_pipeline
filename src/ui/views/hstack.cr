# Horizontal stack that arranges children leading-to-trailing with configurable spacing.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # A horizontal stack layout that arranges children leading to trailing.
  #
  # Children are laid out sequentially along the horizontal axis
  # with configurable spacing and alignment.
  class HStack < View
    # The HIG-conformant default horizontal rhythm for adjacent
    # controls. Mirrors `UI::VStack::DEFAULT_SPACING_PT` (12pt) for
    # symmetry — controls in a row have the same air as rows in a
    # column. See VStack for the Phase 6.10 Rem 1 rationale.
    DEFAULT_SPACING_PT = 12.0

    # Spacing between children in points
    property spacing : Float64 = DEFAULT_SPACING_PT

    # Vertical alignment of children within the stack
    property alignment : Alignment = Alignment::Center

    # Whether every child gets the same width (a tab bar, a row of equal
    # buttons). `fill_horizontal` on one child gives that child the leftover
    # width; this splits the row evenly.
    property fill_equally : Bool = false

    # Whether every child gets the same width. See `fill_equally`.
    def fill_equally? : Bool
      @fill_equally
    end

    # Whether every child keeps the width of its own content, one after the
    # other from the leading edge, and the row's spare width stays free after
    # the last child (or goes to the row's `Spacer`, if it has one). Without
    # it, iOS shares the spare width among the children, so buttons come out
    # equally wide and a long label can wrap in a row that has room for it.
    #
    # It is made for a row of buttons and labels. Turn it on for the outer row
    # and leave the rows inside it plain. An inner row that turns it on too
    # shows all its content while the outer row has room, but its width is not
    # settled yet, and it can squeeze the button before it (#307).
    #
    # It holds for as long as the row is on the screen: when
    # `UI::MountedScreen` changes its buttons or the text of a label, the row
    # looks like a freshly mounted row of the same children. A button directly
    # inside an overlay, a column, a card, a scroll view or a plain inner row
    # has the width of a fresh row, and a scroll view keeps its place and a text
    # field its focus and selection. One case is still open (#307): with an
    # overlay inside a plain inner row, a changed row can have other widths than
    # a fresh one once the outer row is narrow.
    #
    # In a row that is too narrow, the first child gives way first. Its label
    # wraps or is cut short, and every child stays inside the row.
    #
    # Only the iOS renderer reads it. A row on the web, on Android and on the
    # Mac (unless its alignment is `Fill`) keeps natural widths by itself. On
    # the Mac a row inside another row takes the outer row's spare width.
    # `fill_equally` wins over it.
    property natural_widths : Bool = false

    # Whether every child keeps its natural width. See `natural_widths`.
    def natural_widths? : Bool
      @natural_widths
    end

    # Ordered list of child views
    getter children : Array(View) = [] of View

    def initialize(@spacing : Float64 = DEFAULT_SPACING_PT, @alignment : Alignment = Alignment::Center)
    end

    # Append a child view. Returns self for chaining.
    def <<(child : View) : self
      @children << child
      self
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
