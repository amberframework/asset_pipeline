# ScrollLayoutScene — the effect catalog's scene for the scroll and grid
# layout wave (BUILD_PLAN C7): masonry (row 03), the collapsing header
# (row 25), scroll snap (row 39), CSS math (row 54) and scroll padding
# (row 69). The web catalog pages and the macOS capture both render these
# view trees, so the two sides of each catalog card come from the same
# Crystal.

require "../view"

module UI
  module ValidationScenes
    # The scroll and grid layout wave's catalog cards. Plain Crystal class:
    # `.build` for every section, or one section by its id.
    #
    # ```
    # tree = UI::ValidationScenes::ScrollLayoutScene.new.build
    # renderer.render(tree)
    # ```
    class ScrollLayoutScene
      # The `test_id` of each section (its accessibility identifier on
      # AppKit), which the capture tool crops to, in catalog order.
      LIST_OF_SECTION_IDS = {"effect-03-masonry", "effect-25-collapsing-header", "effect-39-scroll-snap",
                             "effect-54-css-math", "effect-69-scroll-padding"}

      # The masonry cards' heights, in order: uneven, so packing shows.
      LIST_OF_CARD_HEIGHTS = [120.0, 64.0, 92.0, 48.0, 136.0, 76.0, 100.0, 56.0, 84.0]

      # How many hues the CSS math palette cycles through.
      HUE_COUNT = 6

      # Every section, one per row, each with room for its demo.
      def build : View
        root = VStack.new(spacing: 40.0, alignment: Alignment::Leading)
        root.padding = EdgeInsets.new(top: 32.0, trailing: 32.0, bottom: 32.0, leading: 32.0)
        LIST_OF_SECTION_IDS.each { |section_id| root << section(section_id) }
        root
      end

      # One section: its heading over its demo.
      def section(section_id : String) : View
        title, demo = case section_id
                      when "effect-03-masonry"           then {"Masonry grid (03)", masonry}
                      when "effect-25-collapsing-header" then {"Collapsing header (25)", collapsing_header}
                      when "effect-39-scroll-snap"       then {"Scroll snap, mandatory and proximity (39)", scroll_snap}
                      when "effect-54-css-math"          then {"Palette cycle and snapped fluid padding (54)", css_math}
                      when "effect-69-scroll-padding"    then {"Scroll padding on a snap carousel (69)", scroll_padding}
                      else                                    raise ArgumentError.new("no scroll layout section #{section_id}")
                      end
        column = VStack.new(spacing: 12.0, alignment: Alignment::Leading)
        heading = Label.new(title)
        heading.font = Font.new(size: 13.0, weight: :semibold)
        column << heading.as(View)
        column << demo
        column.test_id = section_id
        column
      end

      # Nine cards of uneven height in three masonry columns.
      def masonry : View
        grid = Grid.new([Grid::Column.new, Grid::Column.new, Grid::Column.new])
        grid.packing = GridPacking::Masonry
        grid.row_spacing = 12.0
        grid.column_spacing = 12.0
        grid.minimum_width = 420.0
        grid.maximum_width = 420.0
        LIST_OF_CARD_HEIGHTS.each_slice(3).with_index do |heights, row_index|
          row = heights.map_with_index do |height, column_index|
            card(row_index * 3 + column_index, height).as(View)
          end
          grid.add_row(row)
        end
        grid
      end

      private def card(index : Int32, height : Float64) : View
        tile = VStack.new(spacing: 0.0, alignment: Alignment::Leading)
        tile.padding = EdgeInsets.new(top: 10.0, trailing: 12.0, bottom: 10.0, leading: 12.0)
        tile.minimum_height = height
        tile.maximum_height = height
        tile.corner_radius = 12.0
        tile.background = LayoutMath.hsl_color(LayoutMath.cycle_hue_degrees(index, 9) + 200.0, 0.45, 0.88)
        caption = Label.new("Card #{index + 1}")
        caption.font = Font.new(size: 13.0, weight: :semibold)
        caption.text_color = Color.new(r: 0.10, g: 0.12, b: 0.18)
        caption.text_color_role = nil
        tile << caption.as(View)
        tile.test_id = "masonry-card-#{index + 1}"
        tile
      end

      # An inbox whose large title collapses to a compact bar as it scrolls.
      def collapsing_header : View
        list = VStack.new(spacing: 0.0, alignment: Alignment::Leading)
        20.times do |index|
          row = VStack.new(spacing: 2.0, alignment: Alignment::Leading)
          row.padding = EdgeInsets.new(top: 10.0, trailing: 16.0, bottom: 10.0, leading: 16.0)
          sender = Label.new("Message #{index + 1}")
          sender.font = Font.new(size: 14.0, weight: :semibold)
          row << sender.as(View)
          preview = Label.new("A short preview of the message body")
          preview.font = Font.new(size: 12.0)
          preview.text_color_role = LabelRole::Secondary
          row << preview.as(View)
          list << row.as(View)
        end
        scroller = ScrollView.new(list)
        size_viewport(scroller, 360.0, 360.0)
        scroller.collapsing_header = CollapsingHeader.new("Inbox")
        scroller.test_id = "collapsing-header-scroller"
        scroller
      end

      # Two vertical scrollers of full-height sections: one snaps
      # mandatory, one proximity.
      def scroll_snap : View
        pair = HStack.new(spacing: 32.0, alignment: Alignment::Top)
        pair << snap_column("Mandatory", ScrollSnap::Mandatory)
        pair << snap_column("Proximity", ScrollSnap::Proximity)
        pair
      end

      private def snap_column(caption : String, snap : ScrollSnap) : View
        column = VStack.new(spacing: 8.0, alignment: Alignment::Leading)
        label = Label.new(caption)
        label.font = Font.new(size: 12.0)
        label.text_color_role = LabelRole::Secondary
        column << label.as(View)
        pages = VStack.new(spacing: 0.0, alignment: Alignment::Leading)
        {"One", "Two", "Three", "Four", "Five"}.each_with_index do |word, index|
          pages << panel(word, index, width: 200.0, height: 240.0)
        end
        scroller = ScrollView.new(pages)
        size_viewport(scroller, 200.0, 240.0)
        scroller.snap = snap
        scroller.test_id = "snap-#{caption.downcase}"
        column << scroller.as(View)
        column
      end

      # Twelve tiles in two rows of six, whose colors cycle through six hues
      # (CSS `mod()`), with padding grown with the window and snapped to 2 px
      # (CSS `round()`), here for a 1280 pt window.
      def css_math : View
        rows = VStack.new(spacing: 8.0, alignment: Alignment::Leading)
        row = HStack.new(spacing: 8.0, alignment: Alignment::Center)
        padding = DesignTokens::Tokens.default.fluid_spacing.lg.points(1280.0, DesignTokens::Tokens.default.fluid_spacing.snap_rem)
        12.times do |index|
          tile = ZStack.new(alignment: Alignment::Center)
          tile.padding = EdgeInsets.new(top: padding / 2.0, trailing: padding / 2.0, bottom: padding / 2.0, leading: padding / 2.0)
          tile.corner_radius = 8.0
          tile.background = LayoutMath.hsl_color(LayoutMath.cycle_hue_degrees(index, HUE_COUNT), 0.7, 0.5)
          number = Label.new((index + 1).to_s)
          number.font = Font.new(size: 13.0, weight: :semibold)
          number.text_color = Color.new(r: 1.0, g: 1.0, b: 1.0)
          number.text_color_role = nil
          tile << number.as(View)
          tile.test_id = "math-tile-#{index + 1}"
          row << tile.as(View)
          if LayoutMath.cycle_index(index, HUE_COUNT) == HUE_COUNT - 1
            rows << row.as(View)
            row = HStack.new(spacing: 8.0, alignment: Alignment::Center)
          end
        end
        rows
      end

      # A sideways carousel that snaps each panel 10 pt in from the leading
      # edge, so a sliver of the one before stays visible.
      def scroll_padding : View
        strip = HStack.new(spacing: 0.0, alignment: Alignment::Top)
        {"One", "Two", "Three", "Four", "Five"}.each_with_index do |word, index|
          strip << panel(word, index, width: 380.0, height: 200.0)
        end
        scroller = ScrollView.new(strip)
        scroller.scroll_horizontal = true
        scroller.scroll_vertical = false
        size_viewport(scroller, 400.0, 200.0)
        scroller.snap = ScrollSnap::Mandatory
        scroller.scroll_padding = EdgeInsets.new(leading: 10.0)
        scroller.test_id = "scroll-padding-carousel"
        scroller
      end

      # Sizes a scroll view's viewport on every platform: the frame natively,
      # the minimum and maximum size on the web.
      private def size_viewport(scroller : ScrollView, width : Float64, height : Float64) : Nil
        scroller.frame_width = width
        scroller.frame_height = height
        scroller.minimum_width = width
        scroller.maximum_width = width
        scroller.minimum_height = height
        scroller.maximum_height = height
      end

      private def panel(word : String, index : Int32, width : Float64, height : Float64) : View
        # A stack with a spacer either side centers the word on every
        # platform.
        page = VStack.new(spacing: 0.0, alignment: Alignment::Center)
        page << Spacer.new.as(View)
        page.minimum_width = width
        page.maximum_width = width
        page.minimum_height = height
        page.maximum_height = height
        page.background = LayoutMath.hsl_color(LayoutMath.cycle_hue_degrees(index, 5) + 20.0, 0.55, 0.6)
        title = Label.new(word)
        title.font = Font.new(size: 28.0, weight: :bold)
        title.text_color = Color.new(r: 1.0, g: 1.0, b: 1.0)
        title.text_color_role = nil
        page << title.as(View)
        page << Spacer.new.as(View)
        page
      end
    end
  end
end
