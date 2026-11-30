# Skeleton placeholder: a gray block that holds a piece of content's place
# while it loads, with a sweeping shimmer (BUILD_PLAN C4, survey row 18).
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

module UI
  # A placeholder block shown while content loads. It reserves the content's
  # size, so nothing jumps when the content arrives, and a light band sweeps
  # across it (`UI::Effects::SweepingShimmer`).
  #
  # Show it only once loading has passed `delay-busy` (80 ms), and keep it at
  # least `hold-busy-min` (300 ms), as for any busy look.
  #
  # ```
  # UI::Skeleton.new(shape: :line, width: 240.0)
  # UI::Skeleton.new(shape: :circle, width: 40.0)
  # UI::Skeleton.text_block(line_count: 3, width: 280.0)
  # ```
  #
  # The web renders one element with `role="status"` and `aria-busy`; the
  # native renderers draw a rounded rectangle through `fallback_view`.
  class Skeleton < View
    # The placeholder's outline.
    enum Shape
      # A line of text: fully rounded ends, `height` tall.
      Line
      # A media block or card: 8 point corners.
      Block
      # An avatar: a circle `width` across (`height` is ignored).
      Circle
    end

    # A neutral gray, translucent so it reads on light and dark surfaces.
    DEFAULT_FILL = UI::Color.new(r: 0.50, g: 0.52, b: 0.56, a: 0.18)

    property shape : Shape
    property width : Float64
    property height : Float64
    property fill_color : UI::Color = DEFAULT_FILL
    # The motion tokens native timing reads.
    property motion : UI::Motion = UI::Motion.default

    def initialize(@shape : Shape = Shape::Line, @width : Float64 = 240.0, @height : Float64 = 14.0)
    end

    # Lines of text: *line_count* full-width lines, the last one at 60 %.
    def self.text_block(line_count : Int32 = 3, width : Float64 = 280.0, line_height : Float64 = 12.0) : VStack
      block = VStack.new(spacing: line_height * 0.75, alignment: UI::Alignment::Leading)
      line_count.times do |index|
        line_width = index == line_count - 1 && line_count > 1 ? (width * 0.6).round : width
        block << Skeleton.new(shape: Shape::Line, width: line_width, height: line_height).as(View)
      end
      block
    end

    # The placeholder's height on screen: a circle is as tall as it is wide.
    def displayed_height : Float64
      shape.circle? ? width : height
    end

    # The placeholder's corner radius for its shape.
    def placeholder_corner_radius : Float64
      case shape
      in .line?   then displayed_height / 2.0
      in .block?  then 8.0
      in .circle? then width / 2.0
      end
    end

    # The shimmer this placeholder carries.
    def shimmer : UI::Effects::SweepingShimmer
      UI::Effects::SweepingShimmer.new(motion: motion)
    end

    # The native look: a rounded rectangle with the shimmer.
    def fallback_view : View
      placeholder = RoundedRectangle.new(corner_radius: placeholder_corner_radius, width: width, height: displayed_height)
      placeholder.fill_color = fill_color
      placeholder.accessibility_label = accessibility_label || "Loading"
      placeholder.id = id
      placeholder.test_id = test_id
      placeholder.with_effect(shimmer)
      placeholder.adopt_effects_from(self)
      placeholder
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
