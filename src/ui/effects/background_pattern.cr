require "../view"
require "../motion"
require "./surface_support"

module UI
  module Effects
    {% if flag?(:macos) || flag?(:ios) %}
      # The SwiftKit entry point of the background pattern
      # (`Sources/AssetPipelineSwiftKit/Effects/BackgroundPattern.swift`).
      @[Link(framework: "QuartzCore")]
      lib LibSwiftKitBackgroundPattern
        # Tiles the pattern behind the content of *layer*. *pattern_shape* is a
        # `BackgroundPattern::Shape` value; sizes are points; the ink is RGBA.
        fun apsk_effect_background_pattern_attach(layer : Void*, pattern_shape : Int32, cell_size : Float64, mark_width : Float64,
                                                  r : Float64, g : Float64, b : Float64, a : Float64)
      end
    {% end %}

    # A quiet texture behind a view's content: graph paper, a dot grid,
    # diagonal stripes or a checkerboard (survey row 43). For empty states,
    # canvases and hero sections. The view's own background color shows
    # through; the pattern only adds its ink.
    #
    # ```
    # canvas = UI::ZStack.new
    # canvas.with_effect(UI::Effects::BackgroundPattern.new(:dots, cell_size: 20.0))
    # ```
    #
    # | Platform | How |
    # |---|---|
    # | Web | tiled CSS gradients (`linear-gradient`, `radial-gradient`, `repeating-linear-gradient`, `repeating-conic-gradient`) with `background-size`; also the `ap-bg-grid`, `ap-bg-dots`, `ap-bg-stripes` and `ap-bg-checkerboard` utility classes |
    # | macOS and iOS | one tile drawn once with Core Graphics, repeated by a pattern color on a layer behind the content |
    # | Linux | GTK CSS repeating gradients with `background-size`; the checkerboard as two linear gradients, since GTK CSS has no conic gradient |
    #
    # Timing: none. The pattern is static, so it has no motion, no Reduce
    # Motion form beyond its static look, and nothing runs per frame once the
    # tile is drawn.
    struct BackgroundPattern < UI::Effect
      runs_on :render_server

      # The shape of the pattern.
      enum Shape
        # Graph paper: a line every `cell_size` in both directions.
        Grid
        # A dot at the center of every cell.
        Dots
        # 45° stripes, one every `cell_size`.
        Stripes
        # Alternating filled and empty cells.
        Checkerboard

        # The `data-ap-effect` name and utility-class suffix.
        def css_name : String
          to_s.downcase
        end
      end

      CELL_SIZE_RANGE  = 4.0..128.0
      MARK_WIDTH_RANGE = 0.5..64.0

      # The ink when none is given: a translucent mid gray that reads on light
      # and dark surfaces alike.
      DEFAULT_INK = UI::Color.new(r: 0.5, g: 0.5, b: 0.5, a: 0.22)

      getter pattern_shape : Shape
      # The size of one cell, in points.
      getter cell_size : Float64
      # The line width (grid, stripes) or dot diameter (dots), in points.
      # Unused by the checkerboard.
      getter mark_width : Float64
      getter ink : UI::Color

      def initialize(@pattern_shape : Shape = Shape::Grid, cell_size : Float64? = nil, mark_width : Float64? = nil,
                     @ink : UI::Color = DEFAULT_INK)
        @cell_size = cell_size || BackgroundPattern.default_cell_size(@pattern_shape)
        @mark_width = mark_width || BackgroundPattern.default_mark_width(@pattern_shape, @cell_size)
        unless CELL_SIZE_RANGE.includes?(@cell_size)
          raise InvalidOptionError.new("BackgroundPattern cell_size must be #{CELL_SIZE_RANGE.begin} to #{CELL_SIZE_RANGE.end} points, got #{@cell_size}")
        end
        unless MARK_WIDTH_RANGE.includes?(@mark_width) && @mark_width < @cell_size
          raise InvalidOptionError.new("BackgroundPattern mark_width must be #{MARK_WIDTH_RANGE.begin} to #{MARK_WIDTH_RANGE.end} points and less than cell_size (#{@cell_size}), got #{@mark_width}")
        end
      end

      # The cell size a pattern shape starts with, in points.
      def self.default_cell_size(pattern_shape : Shape) : Float64
        case pattern_shape
        when .dots?         then 20.0
        when .stripes?      then 16.0
        when .checkerboard? then 16.0
        else                     24.0
        end
      end

      # The mark width a pattern shape starts with, in points.
      def self.default_mark_width(pattern_shape : Shape, cell_size : Float64) : Float64
        case pattern_shape
        when .dots?         then 3.0
        when .stripes?      then (cell_size / 2.0).round(2)
        when .checkerboard? then 1.0
        else                     1.0
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("pattern-#{pattern_shape.css_name}", [
          UI::Effect::CustomProperty.new("--ap-pattern-cell", Effects.css_px(cell_size)),
          UI::Effect::CustomProperty.new("--ap-pattern-mark", Effects.css_px(mark_width)),
          UI::Effect::CustomProperty.new("--ap-pattern-ink", Effects.css_rgb(ink)),
        ])
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          LibSwiftKitBackgroundPattern.apsk_effect_background_pattern_attach(layer, pattern_shape.value, cell_size, mark_width,
            ink.r, ink.g, ink.b, ink.a)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Stop
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the same pattern, drawn by GTK CSS",
          gtk_technique: "GTK CSS linear-gradient, radial-gradient and repeating-linear-gradient with background-size; the checkerboard as two 45° linear gradients, or gtk_snapshot_append_conic_gradient from code")
      end
    end
  end
end
