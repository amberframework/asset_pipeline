# The web renderer's parts of the scroll and grid layout wave (BUILD_PLAN
# C7): scroll snap and scroll padding (rows 39 and 69), the collapsing header
# (row 25) and masonry packing (row 03). The rules these attributes key off
# are generated with the design tokens
# (`UI::DesignTokens::WebGenerator::LayoutRules`), so every page has them.

module UI
  module Web
    class Renderer < UI::PlatformVisitor
      # Writes a scroll view's snap type, snap alignment and scroll padding.
      # The snap axis is the one it scrolls on; each child of its content
      # stack is a snap point (`[data-ap-snap-align] > * > *`).
      private def apply_scroll_layout_styles(element : Components::Elements::HTMLElement, view : UI::ScrollView) : Nil
        unless view.snap.none?
          axis = if view.scroll_horizontal && view.scroll_vertical
                   "both"
                 elsif view.scroll_horizontal
                   "x"
                 else
                   "y"
                 end
          strictness = view.snap.mandatory? ? "mandatory" : "proximity"
          element.add_style("scroll-snap-type: #{axis} #{strictness}")
          element.set_attribute("data-ap-snap-align", view.snap_align.to_s.downcase)
        end
        padding = view.scroll_padding
        unless padding == UI::EdgeInsets.new
          element.add_style("scroll-padding: #{UI::Effects.css_px(padding.top)} #{UI::Effects.css_px(padding.trailing)} " \
                            "#{UI::Effects.css_px(padding.bottom)} #{UI::Effects.css_px(padding.leading)}")
          # Logical sides, so a right-to-left page keeps the inset on its
          # leading edge.
          element.add_style("scroll-padding-inline: #{UI::Effects.css_px(padding.leading)} #{UI::Effects.css_px(padding.trailing)}")
        end
        if view.collapsing_header
          element.set_attribute("data-ap-collapsing-scroller", "")
        end
      end

      # The collapsing header: a sticky bar at the top of the scroll content
      # whose top sits `collapse_distance` above the scroller, so the bar
      # loses that height one to one with the scroll; its title shrinks by a
      # scale transform and its tint fades in by opacity, both on the
      # scroll timeline (compositor-only properties).
      private def collapsing_header_element(header : UI::CollapsingHeader) : Components::Elements::HTMLElement
        bar = Components::Elements::Div.new
        bar.set_attribute("data-ap-collapsing-header", "")
        bar.set_attribute("role", "heading")
        bar.set_attribute("aria-level", "1")
        bar.add_style("--ap-header-expanded: #{UI::Effects.css_px(header.expanded_height)}; " \
                      "--ap-header-collapsed: #{UI::Effects.css_px(header.collapsed_height)}; " \
                      "--ap-header-distance: #{UI::Effects.css_px(header.collapse_distance)}; " \
                      "--ap-header-title-size: #{UI::Effects.css_px(header.expanded_title_size)}; " \
                      "--ap-header-title-scale: #{(header.collapsed_title_size / header.expanded_title_size).round(4)}")
        title = Components::Elements::Span.new
        title.set_attribute("data-ap-header-title", "")
        title << header.title
        bar.add_child(title)
        bar
      end

      # Masonry packing: CSS grid with `grid-template-rows: masonry` where
      # the browser has it, `display: grid-lanes` where it has that, and
      # multi-column flow otherwise (LayoutRules writes all three).
      private def apply_masonry_styles(element : Components::Elements::HTMLElement, view : UI::Grid, column_count : Int32) : Nil
        columns = {column_count, 1}.max
        element.set_attribute("data-ap-packing", "masonry")
        element.add_style("--ap-masonry-columns: #{columns}; --ap-masonry-row-gap: #{UI::Effects.css_px(view.row_spacing)}; " \
                          "--ap-masonry-column-gap: #{UI::Effects.css_px(view.column_spacing)}; " \
                          "gap: #{view.row_spacing}px #{view.column_spacing}px")
      end
    end
  end
end
