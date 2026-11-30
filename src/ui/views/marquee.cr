# Marquee: a strip of items that scrolls sideways on a seamless loop, for a
# logo wall or a ticker (BUILD_PLAN C4, survey row 05).
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

module UI
  # A seamless scrolling strip. It holds its items twice, side by side, and
  # slides left by one copy's width on a loop (`UI::Effects::MarqueeScroll`),
  # so the last frame matches the first. The second copy is hidden from
  # assistive technology. On the web it pauses while the pointer is over it;
  # under Reduce Motion it stands still.
  #
  # ```
  # UI::Marquee.new(["Nimbus", "Hexlab", "Quartz", "Lumen"], width: 480.0)
  # ```
  class Marquee < View
    property list_of_items : Array(String)
    property width : Float64
    property height : Float64 = 28.0
    property item_spacing : Float64 = 32.0
    # The motion tokens native timing reads.
    property motion : UI::Motion = UI::Motion.default

    def initialize(@list_of_items : Array(String), @width : Float64 = 480.0)
    end

    # The scroll this strip carries.
    def marquee_scroll : UI::Effects::MarqueeScroll
      UI::Effects::MarqueeScroll.new(motion: motion)
    end

    # One copy of the items, with the item spacing after the last one too, so
    # the two copies join at the same spacing.
    def item_copy : HStack
      copy = HStack.new(spacing: item_spacing, alignment: UI::Alignment::Center)
      list_of_items.each { |item| copy << Label.new(item).as(View) }
      copy.padding = EdgeInsets.new(trailing: item_spacing)
      copy
    end

    # The native look: a sideways-only scroll view of `width` holding the
    # strip of two copies, which the marquee effect slides. (A swipe can
    # still scroll it.)
    def fallback_view : View
      track = HStack.new(spacing: 0.0, alignment: UI::Alignment::Center)
      track << item_copy.as(View)
      track << item_copy.as(View)
      track.with_effect(marquee_scroll)
      window = ScrollView.new(track)
      window.scroll_horizontal = true
      window.scroll_vertical = false
      window.shows_indicators = false
      window.frame_width = width
      window.frame_height = height
      window.accessibility_label = accessibility_label
      window.id = id
      window.test_id = test_id
      window.adopt_effects_from(self)
      window
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
