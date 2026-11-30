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

    # The strip the scroll slides: both copies side by side, carrying the
    # marquee scroll. It keeps its own width, two copies wide, so it is wider
    # than the window that clips it.
    def strip : HStack
      strip = HStack.new(spacing: 0.0, alignment: UI::Alignment::Center)
      strip << item_copy.as(View)
      strip << item_copy.as(View)
      strip.with_effect(marquee_scroll)
    end

    # The strip with each copy drawn as one label (the items joined by
    # spaces), the copies `item_spacing` apart and `item_spacing` after the
    # second, so sliding by half the strip shows no seam. AppKit mounts this
    # one: it widens the joins inside each label to `item_spacing`
    # (`copy_items_separated`), so the strip looks like `strip` with three
    # native views in place of nine.
    def copy_label_strip : HStack
      strip = HStack.new(spacing: item_spacing, alignment: UI::Alignment::Center)
      2.times do
        copy = Label.new(list_of_items.join(" "))
        copy.number_of_lines = 1
        strip << copy.as(View)
      end
      strip.padding = EdgeInsets.new(trailing: item_spacing)
      strip.with_effect(marquee_scroll)
    end

    # The items separated by U+001F, which no item shows, for the native
    # call that widens the joins of a copy label.
    def copy_items_separated : String
      list_of_items.join('\u{1F}')
    end

    # The look on a renderer with no marquee view of its own: a sideways-only
    # scroll view of `width` holding the strip. (A swipe can still scroll it.)
    # AppKit and UIKit build a plain clipping view instead, which takes no
    # swipe and mounts fewer native views; the web draws its own markup.
    def fallback_view : View
      window = ScrollView.new(strip)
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
