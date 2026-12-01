# Two-dimensional layout that arranges children in rows and columns.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # Grid — Two-dimensional layout that arranges children in rows and columns.
  class Grid < View
    record Column,
      alignment : Alignment = Alignment::Leading,
      minimum_width : Float64? = nil

    property children : Array(Array(View)) = [] of Array(View)
    property columns : Array(Column) = [] of Column
    property row_spacing : Float64 = 8.0
    property column_spacing : Float64 = 8.0
    property alignment : Alignment = Alignment::Leading
    # Rows (the default) or masonry (row 03): cells flow in order into the
    # shortest of `column_count` columns.
    property packing : GridPacking = GridPacking::Rows

    def initialize(@columns : Array(Column) = [] of Column)
    end

    # Add a row of views
    def add_row(views : Array(View))
      @children << views
    end

    # Convenience to add a row with a block
    def add_row(&)
      row = [] of View
      yield row
      @children << row
    end

    def row_count : Int32
      @children.size
    end

    def column_count : Int32
      columns.empty? ? (@children.first?.try(&.size) || 0) : columns.size
    end

    # Every cell in order, row by row: the flow a masonry grid packs.
    def list_of_cells : Array(View)
      @children.flatten
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
