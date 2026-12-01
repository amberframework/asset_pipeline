# The scroll-linked collapsing large-title header (BUILD_PLAN wave C7,
# survey row 25).

module UI
  # A large title bar at the top of a `UI::ScrollView` that shrinks to a
  # compact bar as the content scrolls, tied directly to the scroll position:
  # scrolled `collapse_distance` points (the height it loses), it is fully
  # compact; scrolling back grows it again. The title shrinks by a scale
  # transform, so the text is laid out once.
  #
  # The web runs it on `animation-timeline: scroll()` (off the main thread
  # where supported; ap-controls.js's scroll fallback elsewhere). macOS sets
  # its progress from the clip view's bounds-changed notification on the main
  # thread, so it ships behind the per-frame gate. iOS uses the same header.
  #
  # The header follows the person's own scrolling, so Reduce Motion leaves it
  # unchanged: nothing moves unless they scroll.
  #
  # ```
  # scroller = UI::ScrollView.new(list)
  # scroller.collapsing_header = UI::CollapsingHeader.new("Inbox")
  # ```
  struct CollapsingHeader
    getter title : String
    getter expanded_height : Float64
    getter collapsed_height : Float64
    getter expanded_title_size : Float64
    getter collapsed_title_size : Float64

    def initialize(@title : String, @expanded_height : Float64 = 152.0, @collapsed_height : Float64 = 64.0,
                   @expanded_title_size : Float64 = 32.0, @collapsed_title_size : Float64 = 22.0)
      raise ArgumentError.new("collapsed_height must be less than expanded_height") unless @collapsed_height < @expanded_height
      raise ArgumentError.new("title sizes must be greater than 0") unless @expanded_title_size > 0.0 && @collapsed_title_size > 0.0
    end

    # Scrolled points over which the header goes from expanded to compact:
    # the height it loses, so the content under it moves one to one with
    # the scroll, as a sticky header does on the web.
    def collapse_distance : Float64
      expanded_height - collapsed_height
    end

    # How far the header has collapsed at a scroll offset, from 0.0
    # (expanded) to 1.0 (compact).
    def progress_at(scroll_offset : Float64) : Float64
      (scroll_offset / collapse_distance).clamp(0.0, 1.0)
    end

    # The header's height at *progress*.
    def height_at(progress : Float64) : Float64
      expanded_height + (collapsed_height - expanded_height) * progress.clamp(0.0, 1.0)
    end

    # The title's point size at *progress*.
    def title_size_at(progress : Float64) : Float64
      expanded_title_size + (collapsed_title_size - expanded_title_size) * progress.clamp(0.0, 1.0)
    end
  end
end
