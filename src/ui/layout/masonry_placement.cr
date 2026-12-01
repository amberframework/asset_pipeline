# Masonry packing for `UI::Grid` (BUILD_PLAN wave C7, survey row 03).

module UI
  # How a `UI::Grid` packs its cells.
  #
  # - `Rows`: each row lines up to its tallest cell (CSS grid rows).
  # - `Masonry`: cells flow in order into the shortest column, so cards of
  #   different heights pack upward with no gaps (`grid-template-rows:
  #   masonry` on the web, with a multi-column fallback; a custom layout on
  #   macOS and iOS that runs only when the cells or the width change).
  enum GridPacking
    Rows
    Masonry
  end

  # The shortest-column rule every native masonry layout follows. Placement
  # depends only on the cells' heights and the column count, so it runs when
  # they change, never per frame.
  #
  # ```
  # UI::MasonryPlacement.list_of_columns([100.0, 40.0, 60.0, 30.0], column_count: 2, spacing: 8.0)
  # # => [0, 1, 1, 0]
  # ```
  module MasonryPlacement
    # The column each cell goes in, in order. A tie goes to the leftmost
    # (leading) column.
    def self.list_of_columns(list_of_heights : Array(Float64), column_count : Int32, spacing : Float64 = 0.0) : Array(Int32)
      raise ArgumentError.new("column_count must be at least 1") if column_count < 1
      list_of_column_heights = Array(Float64).new(column_count, 0.0)
      list_of_heights.map do |height|
        column = (0...column_count).min_by { |index| list_of_column_heights[index] }
        list_of_column_heights[column] += height + (list_of_column_heights[column] > 0.0 ? spacing : 0.0)
        column
      end
    end
  end
end
