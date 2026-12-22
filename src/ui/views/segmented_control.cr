# Horizontal segmented selector for picking one option from a small set.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../icon"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # SegmentedControl — Horizontal segmented selector for picking one option from a small set.
  class SegmentedControl < View
    # One vector per segment in label order, or an empty array for labels alone.
    property segment_icons : Array(UI::Icon::Glyph) = [] of UI::Icon::Glyph

    # Keeps its natural size in a `UI::ZStack` (`View#fills_overlay?`).
    def fills_overlay? : Bool
      false
    end

    property segments : Array(String) = [] of String
    property selected_index : Int32 = 0
    property on_change : Proc(Int32, Nil)? = nil
    # How the control draws its selection: the platform's own control
    # (`Automatic`), the connected button group (`Connected`), or a gliding
    # pill indicator (`Gliding`). Every style keeps the same selection
    # behavior and the same `on_change`.
    property style : SegmentedControlStyle = SegmentedControlStyle::Automatic

    def initialize(@segments : Array(String) = [] of String, @selected_index : Int32 = 0)
      @id = "segments"
    end

    def initialize(@segments : Array(String), @selected_index : Int32 = 0, &block : Int32 -> Nil)
      @id = "segments"
      @on_change = block
    end

    def selected_segment : String?
      if selected_index >= 0 && selected_index < segments.size
        segments[selected_index]
      end
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
