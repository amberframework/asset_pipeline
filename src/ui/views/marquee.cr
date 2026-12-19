# Marquee: a strip of items that scrolls sideways on a seamless loop, for a
# logo wall or a ticker (BUILD_PLAN C4, survey row 05).
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

module UI
  # A seamless scrolling strip. It holds its items in equal copies, side by
  # side, each followed by one item gap, and slides left by one copy and gap
  # (one period) on a loop (`UI::Effects::MarqueeScroll`), so the last frame
  # matches the first. The strip holds enough copies that the window shows
  # text across the whole loop, whatever the window's width. Every copy after
  # the first is hidden from assistive technology. On the web it pauses while
  # the pointer is over it; under Reduce Motion it stands still.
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

    # The scroll for a strip of *copy_count* equal copies: it slides by one
    # copy, the strip's width divided by *copy_count*.
    def marquee_scroll(copy_count : Int32 = 2) : UI::Effects::MarqueeScroll
      UI::Effects::MarqueeScroll.new(motion: motion, copy_count: copy_count)
    end

    # The most copies `copy_count_to_cover` asks for, so a period measured
    # near zero yields a bounded strip instead of an Int32 overflow (#194).
    MAXIMUM_COPY_COUNT = 1_000_u16

    # The most rounds `item_rounds_per_copy` asks for, for the same reason.
    MAXIMUM_ITEM_ROUNDS = 1_000_u16

    # How many copies a strip needs when one period (a copy and its gap) is
    # *period* points wide: enough that the window, slid on by up to one
    # period, still ends inside the strip, and at most `MAXIMUM_COPY_COUNT`.
    # A period that could not be measured, or a width that is not above
    # zero, gets the two copies a seamless loop needs at least.
    def copy_count_to_cover(period : Float64) : Int32
      return 2 unless period > 0.0
      copies_across = width / period
      # Not above zero covers NaN, zero and every negative quotient, so the
      # ceiling below is always between 1 and MAXIMUM_COPY_COUNT.
      return 2 unless copies_across > 0.0
      return MAXIMUM_COPY_COUNT.to_i32 unless copies_across < MAXIMUM_COPY_COUNT
      (copies_across.ceil.to_i32 + 1).clamp(2, MAXIMUM_COPY_COUNT.to_i32)
    end

    # How many times each copy repeats the items so that one copy and its
    # gap cover the window without measuring any text, for a renderer that
    # cannot measure it (the web's markup, the fallback strip). Each item is
    # followed by one gap, so one round of the items is at least
    # `item_spacing` times their count wide, whatever the font. It asks for
    # at most `MAXIMUM_ITEM_ROUNDS`.
    def item_rounds_per_copy : Int32
      round_floor = item_spacing * list_of_items.size
      return 1 unless round_floor > 0.0
      rounds_across = width / round_floor
      return 1 unless rounds_across > 0.0
      return MAXIMUM_ITEM_ROUNDS.to_i32 unless rounds_across < MAXIMUM_ITEM_ROUNDS
      rounds_across.ceil.to_i32.clamp(1, MAXIMUM_ITEM_ROUNDS.to_i32)
    end

    # One copy of the items, *rounds* times over, with the item spacing after
    # the last one too, so copies join at the same spacing.
    def item_copy(rounds : Int32 = 1) : HStack
      copy = item_row(rounds)
      copy.padding = EdgeInsets.new(trailing: item_spacing)
      copy
    end

    # The items in a row, `item_spacing` apart, *rounds* times over, with
    # nothing after the last one.
    def item_row(rounds : Int32 = 1) : HStack
      row = HStack.new(spacing: item_spacing, alignment: UI::Alignment::Center)
      rounds.times do
        list_of_items.each { |item| row << Label.new(item).as(View) }
      end
      row
    end

    # The strip the fallback scroll view slides: two copies side by side,
    # each repeating the items until it covers the window
    # (`item_rounds_per_copy`), carrying the marquee scroll. It keeps its own
    # width, so it is wider than the window that clips it.
    def strip : HStack
      rounds = item_rounds_per_copy
      strip = HStack.new(spacing: 0.0, alignment: UI::Alignment::Center)
      strip << item_copy(rounds).as(View)
      strip << item_copy(rounds).as(View)
      strip.with_effect(marquee_scroll)
    end

    # The empty strip AppKit and UIKit fill with *copy_count* copies (one
    # `APSKMarqueeCopyView` each on AppKit, one `item_row` each on UIKit):
    # the copies `item_spacing` apart and `item_spacing` after the last, so
    # the strip is *copy_count* periods wide and sliding by one period shows
    # no seam.
    def copy_strip(copy_count : Int32 = 2) : HStack
      strip = HStack.new(spacing: item_spacing, alignment: UI::Alignment::Center)
      strip.padding = EdgeInsets.new(trailing: item_spacing)
      strip.with_effect(marquee_scroll(copy_count))
    end

    # The items separated by U+001F, which no item shows, for the native
    # call that makes a copy label.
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
